"""Extract recipe task - extracts recipe data from import items."""

import asyncio
import json
import logging

from utils import constants
from utils.api.endpoint import success
from utils.constants import STAGE_EXTRACTED
from utils.logging import log_stage_transition
from utils.models.import_item import ImportItem
from utils.models.import_job import ImportJob
from utils.models.user import User
from utils.services.ai_consent import (
    AI_CONSENT_REQUIRED_CODE,
    AI_CONSENT_REQUIRED_MESSAGE,
    ai_consent_scope,
)
from utils.services.aws import AWSService
from utils.services.celery import celery_app
from utils.services.recipe_extractors import (
    ExtractionResult,
    extract_recipe_from_image,
    extract_recipe_from_text,
    extract_recipe_from_url,
)
from utils.services.recipe_extractors.confidence_heuristic import apply_inference_penalty
from utils.services.recipe_extractors.inference_guardrails import apply_guardrails
from utils.services.recipe_extractors.video_extractor import extract_recipe_from_video
from utils.services.units import normalize_unit_display
from utils.services.url_classifier import is_social_media_url
from utils.tasks.task import BaseTask

logger = logging.getLogger(__name__)


def _serialize_recipe(recipe, extractor_used: str | None, session) -> dict:
    """Serialize an ExtractedRecipe into the `parsed_recipe` JSONB shape.

    Structured `steps`, when available, are the preferred format
    downstream. `create_recipe_task` already reads this field and
    creates one recipe_step row per entry. When the extractor couldn't
    produce structured steps (or the LLM returned malformed data) we
    fall through to the legacy `instructions` string, which
    `create_recipe_task` splits with a regex.

    `unit` on each ingredient is run through `normalize_unit_display`
    (riip-2) so freeform LLM output ("tablespoon") gets coerced to the
    canonical token ("tbsp") before the parsed_recipe JSON ever lands.
    """
    steps_dict = (
        [
            {
                "order": s.order,
                "instruction": s.instruction,
                # cmt-1 — pass through the raw `timers` list. Clamp +
                # filter happens at persist time in create_recipe_task.
                "timers": list(getattr(s, "timers", []) or []),
            }
            for s in recipe.steps
        ]
        if recipe.steps
        else None
    )
    return {
        "name": recipe.name,
        "description": recipe.description,
        "ingredients": [
            {
                "text": ing.text,
                "quantity": ing.quantity,
                "unit": normalize_unit_display(
                    ing.unit, session, context={"path": "extract_recipe_task"}
                ),
                "name": ing.name,
                "notes": ing.notes,
                "is_optional": ing.is_optional,
            }
            for ing in recipe.ingredients
        ],
        "steps": steps_dict,
        "instructions": recipe.instructions,
        "servings": recipe.servings,
        "prep_time_minutes": recipe.prep_time_minutes,
        "cook_time_minutes": recipe.cook_time_minutes,
        "total_time_minutes": recipe.total_time_minutes,
        "image_url": recipe.image_url,
        "source_url": recipe.source_url,
        "author": recipe.author,
        "cuisine": recipe.cuisine,
        "category": recipe.category,
        "keywords": recipe.keywords,
        "primary_vibe": recipe.primary_vibe,
        "secondary_vibe": recipe.secondary_vibe,
        # irrd-3 — persisted at the top level of parsed_recipe for easy
        # hoisting onto GetImportItem / ListImportItems responses.
        # `getattr` guards against mock callers that don't set these.
        "confidence_score": getattr(recipe, "confidence_score", None),
        "confidence_source": getattr(recipe, "confidence_source", None),
        # efi-3 — persisted at the top level of parsed_recipe so
        # `GetImportItem` / `list_import_items` / `list_import_jobs`
        # can hoist the list to their response root (efi-4). Defensive
        # list() copy so later mutations to `recipe` don't leak through
        # the stored JSONB.
        "inferred_fields": list(getattr(recipe, "inferred_fields", []) or []),
        "extractor_used": extractor_used,
    }


def _apply_inference_post_processing(recipe, import_item_id: str | None) -> None:
    """efi-3 — guardrails + penalty for one ``ExtractedRecipe``.

    Mutates ``recipe`` in place:
      1. ``apply_guardrails`` clamps / truncates out-of-range numeric
         values, truncates over-long strings, and drops bogus vibes from
         ``inferred_fields`` entirely.
      2. ``apply_inference_penalty`` subtracts a flat 0.05 per remaining
         inferred field (capped at 5 = 0.25) from the already-resolved
         confidence score. No-op when the count is zero. When the
         extractor didn't run ``resolve_confidence`` (legacy / mock
         paths) and ``confidence_score`` is ``None``, skip the penalty
         rather than crashing — the score can stay null for downstream
         resolution.
    """
    apply_guardrails(recipe, import_item_id)
    score = getattr(recipe, "confidence_score", None)
    if score is None:
        return
    recipe.confidence_score = apply_inference_penalty(
        score, len(getattr(recipe, "inferred_fields", []) or [])
    )


class ExtractRecipeTask(BaseTask):
    """Extract recipe data from import items.

    Uses tiered extraction approach:
    1. JSON-LD (free)
    2. Microdata (free) - future
    3. Site-specific scrapers (free) - future
    4. AI extraction (paid, ~$0.002 per recipe)
    """

    name = "extract_recipe_task"

    def _aws_service(self) -> AWSService:  # pragma: no cover — mocked in tests
        return AWSService(region=constants.AWS_REGION)

    def execute(self, item_ids: list[str]):
        """Extract recipe data from the given items.

        Args:
            item_ids: List of ImportItem IDs to process.

        Returns:
            Success response with extraction results.
        """
        results = []

        for item_id in item_ids:
            result = self._extract_single_item(item_id)
            results.append(result)

        return success({
            "processed": len(results),
            "results": results,
        })

    def _extract_single_item(self, item_id: str) -> dict:
        """Extract recipe from a single import item."""
        item = self.database.find_by(ImportItem, id=item_id)
        if not item:
            return {"item_id": item_id, "error": "Item not found"}

        # Update status
        item.status = "extracting"
        self.database.db.commit()

        # Stage-transition audit (irrd-2): entering the extract stage.
        log_stage_transition(
            import_item_id=item.id,
            stage=STAGE_EXTRACTED,
            status="started",
        )

        try:
            # aicns1: consent is read from the job's owner now, at execution
            # time, not when the job was queued. A withdrawal stops items that
            # were already waiting, and an item queued before the user
            # answered the prompt is not run on their behalf.
            with ai_consent_scope(self._import_owner(item)) as ai_allowed:
                self._extract_by_source(item, ai_allowed)

            # Stage-transition audit (irrd-2): extraction produced a
            # parsed_recipe. Preview is the pretty-printed JSON (truncation
            # happens inside the helper).
            preview = None
            if item.parsed_recipe:
                try:
                    preview = json.dumps(
                        item.parsed_recipe, indent=2, default=str, sort_keys=True
                    )
                except Exception:
                    preview = None
            log_stage_transition(
                import_item_id=item.id,
                stage=STAGE_EXTRACTED,
                status="ok",
                raw_output_preview=preview,
            )

            return {
                "item_id": item_id,
                "status": item.status,
                "ai_cost_cents": item.ai_cost_cents,
            }

        except Exception as e:
            logger.exception("Error extracting recipe for item %s", item_id)
            item.status = "failed"
            item.error_message = str(e)
            item.error_code = "EXTRACTION_ERROR"
            item.retry_count += 1
            self.database.db.commit()

            # Stage-transition audit (irrd-2): extract stage failed.
            log_stage_transition(
                import_item_id=item.id,
                stage=STAGE_EXTRACTED,
                status="failed",
                error_message=str(e),
            )

            self._update_job_counts(item.import_job_id)

            # abi-2a: `import_failed` user_activity rows are no longer
            # written — push dispatch reads import_item state directly,
            # and the Notifications-tab allow-list (abi-1) excludes the
            # `import_*` types. Failure surface is the Imports-tab
            # Failed section, not the bell.

            return {
                "item_id": item_id,
                "status": "failed",
                "error": str(e),
            }

    def _import_owner(self, item: ImportItem) -> User | None:
        """The user whose consent governs this item: the import job's owner.

        None when the job or user row is gone, which `ai_consent_scope`
        treats as no consent.
        """
        job = self.database.find_by(ImportJob, id=item.import_job_id)
        if job is None:
            return None
        return self.database.find_by(User, id=job.user_id)

    def _extract_by_source(self, item: ImportItem, ai_allowed: bool) -> None:
        """Route one item to its extractor. Every branch updates `item`.

        Photo, shared-image and social-video items have no extractor without
        AI, so without consent they fail with `AI_CONSENT_REQUIRED` before
        any bytes are read. Web URLs still import from structured recipe data
        (JSON-LD); the AI fallback and the ingredient parse pass skip
        themselves inside the extractor registry. Raw-data items never use AI.
        """
        needs_ai = item.source_type in ("photo", "image") or bool(
            item.source_url and is_social_media_url(item.source_url)
        )
        if needs_ai and not ai_allowed:
            self._update_item_from_result(
                item,
                ExtractionResult(
                    success=False,
                    error_message=AI_CONSENT_REQUIRED_MESSAGE,
                    error_code=AI_CONSENT_REQUIRED_CODE,
                ),
            )
        elif item.source_type == "photo":
            # Extract from OCR text using AI
            ocr_text = (item.raw_data or {}).get("text", "")
            result = extract_recipe_from_text(ocr_text)
            self._update_item_from_result(item, result)
        elif item.source_type == "image":
            # share-img-1: iOS share-extension photos. Bytes live in
            # S3 (`imports/{user_id}/<uuid>.<ext>`); fetch and pass
            # straight to gpt-4o-mini vision. ParseSourceTask is a
            # no-op for `image`, so this is the first place the
            # bytes are read. s3_key is stored both on the dedicated
            # column and inside raw_data (start_import writes both);
            # prefer the column.
            s3_key = item.s3_key or (item.raw_data or {}).get("s3_key")
            if not s3_key:
                raise ValueError("image ImportItem missing s3_key")
            bucket = constants.S3_IMPORTS_BUCKET
            aws = self._aws_service()
            image_bytes = aws.read_object(s3_key, bucket)
            result = extract_recipe_from_image(image_bytes)
            self._update_item_from_result(item, result)
        elif item.source_url and is_social_media_url(item.source_url):
            # Extract from social media video metadata
            result = extract_recipe_from_video(item.source_url)
            self._update_item_from_result(item, result)
        elif item.source_url:
            # Extract from URL
            result = asyncio.run(
                extract_recipe_from_url(
                    item.source_url,
                    use_ai_fallback=True,
                )
            )
            self._update_item_from_result(item, result)
        else:
            # Extract from raw_data (spreadsheet row)
            self._extract_from_raw_data(item)

    def _update_item_from_result(self, item: ImportItem, result: ExtractionResult):
        """Update import item from extraction result.

        When the extractor returns multiple recipes (`len(recipes) > 1`),
        fans out siblings on the same ImportJob, one ImportItem per
        recipe. The first recipe lands in the original item; the rest
        are new rows with copies of `raw_data` (same s3_keys) plus a
        `recipe_index` ordinal for dedupe/traceability. `total_items` is
        bumped atomically. Post-extraction, items rest in `awaiting_review`
        until the user approves (or the item is dismissed); approval
        dispatches `create_recipe_task`.
        """
        item.ai_cost_cents = result.ai_cost_cents

        if not (result.success and result.recipes):
            item.status = "failed"
            item.error_message = result.error_message
            item.error_code = result.error_code
            item.retry_count += 1
            self.database.db.commit()
            self._update_job_counts(item.import_job_id)
            return

        recipes = result.recipes
        extractor_used = result.extractor_used

        # efi-3 — clamp / truncate / drop inferred values, then apply
        # the confidence penalty based on the POST-guardrail inferred
        # count. The first recipe has a real item_id; sibling recipes
        # get ``None`` because their ImportItem rows don't exist yet
        # (audit rows still land, just without the id linkage).
        _apply_inference_post_processing(recipes[0], str(item.id))
        for extra in recipes[1:]:
            _apply_inference_post_processing(extra, None)

        # Write the first recipe into the existing item.
        item.parsed_recipe = _serialize_recipe(recipes[0], extractor_used, self.database.db)
        item.raw_data = {**(item.raw_data or {}), "recipe_index": 0}
        item.status = "awaiting_review"
        item.last_successful_stage = STAGE_EXTRACTED

        # Fan out siblings for recipes[1..N-1].
        siblings: list[ImportItem] = []
        if len(recipes) > 1:
            siblings = self._create_fanout_siblings(item, recipes, extractor_used)

        self.database.db.commit()

        # Job AI cost only reflects the original extractor call; siblings
        # contribute 0 so we don't double-count.
        job = self.database.find_by(ImportJob, id=item.import_job_id)
        if job:
            if result.ai_cost_cents > 0:
                job.total_ai_cost_cents += result.ai_cost_cents
            if siblings:
                job.total_items = (job.total_items or 0) + len(siblings)
            self.database.db.commit()

        self._update_job_counts(item.import_job_id)

    def _create_fanout_siblings(
        self,
        original: ImportItem,
        recipes: list,
        extractor_used: str | None,
    ) -> list[ImportItem]:
        """Create sibling ImportItems for recipes[1..N-1].

        Idempotent: if a sibling for `(import_job_id, s3_keys, recipe_index)`
        already exists (e.g. this task was retried by Celery), skip it.
        Returns the list of newly-created siblings for downstream bookkeeping.
        """
        from sqlalchemy import select

        base_raw = dict(original.raw_data or {})
        source_keys = base_raw.get("s3_keys") or []

        # One query to find which recipe_index values are already materialized
        # on this job. The dedupe key is (job_id, s3_keys, recipe_index) per
        # the epic; in practice s3_keys is a stable list for a single photo
        # import, so comparing s3_keys at the Python layer is sufficient.
        existing = self.database.db.scalars(
            select(ImportItem).where(ImportItem.import_job_id == original.import_job_id)
        ).all()
        existing_indices: set[int] = set()
        for row in existing:
            rd = row.raw_data or {}
            if rd.get("s3_keys") == source_keys and "recipe_index" in rd:
                try:
                    existing_indices.add(int(rd["recipe_index"]))
                except (TypeError, ValueError):
                    continue

        created: list[ImportItem] = []
        for idx in range(1, len(recipes)):
            if idx in existing_indices:
                logger.info(
                    "Skipping fanout for item %s recipe_index=%d (already exists)",
                    original.id,
                    idx,
                )
                continue
            sibling = ImportItem(
                import_job_id=original.import_job_id,
                source_type=original.source_type,
                source_reference=original.source_reference,
                source_url=original.source_url,
                status="awaiting_review",
                last_successful_stage=STAGE_EXTRACTED,
                parsed_recipe=_serialize_recipe(
                    recipes[idx], extractor_used, self.database.db
                ),
                raw_data={**base_raw, "recipe_index": idx},
                ai_cost_cents=0,
            )
            self.database.create(sibling)
            created.append(sibling)
        return created

    def _extract_from_raw_data(self, item: ImportItem):
        """Extract recipe from raw spreadsheet/form data.

        This handles cases where the recipe data was provided directly
        rather than as a URL to scrape.
        """
        raw = item.raw_data
        if not raw:
            item.status = "failed"
            item.error_message = "No raw data to extract from"
            item.error_code = "NO_RAW_DATA"
            self.database.db.commit()
            return

        # Map raw data to parsed recipe format
        item.parsed_recipe = {
            "name": raw.get("name") or raw.get("title") or "Untitled Recipe",
            "description": raw.get("description"),
            "ingredients": self._parse_raw_ingredients(raw.get("ingredients", [])),
            "instructions": raw.get("instructions") or raw.get("directions"),
            "servings": raw.get("servings"),
            "prep_time_minutes": raw.get("prep_time") or raw.get("prep_time_minutes"),
            "cook_time_minutes": raw.get("cook_time") or raw.get("cook_time_minutes"),
            "image_url": raw.get("image_url") or raw.get("image"),
            "source_url": raw.get("source_url") or raw.get("url"),
        }
        item.status = "awaiting_review"
        item.last_successful_stage = STAGE_EXTRACTED
        self.database.db.commit()

    def _parse_raw_ingredients(self, ingredients) -> list[dict]:
        """Parse ingredients from raw data format."""
        if not ingredients:
            return []

        if isinstance(ingredients, str):
            # Split by newlines
            lines = [line.strip() for line in ingredients.split("\n") if line.strip()]
            return [{"text": line} for line in lines]

        if isinstance(ingredients, list):
            result = []
            for ing in ingredients:
                if isinstance(ing, str):
                    result.append({"text": ing})
                elif isinstance(ing, dict):
                    result.append({
                        "text": ing.get("text", ""),
                        "quantity": ing.get("quantity"),
                        # Coerce freeform unit input to canonical (riip-2).
                        "unit": normalize_unit_display(
                            ing.get("unit"),
                            self.database.db,
                            context={"path": "extract_recipe_task.raw_data"},
                        ),
                        "name": ing.get("name"),
                    })
            return result

        return []

    def _update_job_counts(self, import_job_id):
        """Update import job processed/failed counts."""
        job = self.database.find_by(ImportJob, id=import_job_id)
        if not job:
            return

        # Count items in each status
        from sqlalchemy import func

        counts = self.database.db.query(
            ImportItem.status,
            func.count(ImportItem.id)
        ).filter(
            ImportItem.import_job_id == import_job_id
        ).group_by(ImportItem.status).all()

        status_counts = dict(counts)

        job.processed_items = sum(
            status_counts.get(s, 0)
            for s in ["matching", "awaiting_review", "approved", "completed", "failed", "skipped"]
        )
        job.failed_items = status_counts.get("failed", 0)
        job.succeeded_items = status_counts.get("completed", 0)
        job.pending_review_items = status_counts.get("awaiting_review", 0)

        previous_status = job.status

        # Cancelled is a terminal, user-driven state. Don't silently
        # flip a cancelled job to failed / completed / awaiting_review
        # — otherwise we'd fire a surprise IMPORT_FAILED push (sched-2).
        if previous_status == "cancelled":
            self.database.db.commit()
            return

        # Check if job is complete
        total_processed = job.processed_items
        if total_processed >= job.total_items:
            if job.failed_items == job.total_items:
                job.status = "failed"
            elif job.pending_review_items > 0:
                job.status = "awaiting_review"
            else:
                job.status = "completed"

        self.database.db.commit()

        if (
            job.status == "awaiting_review"
            and previous_status != "awaiting_review"
        ):
            from utils.services.import_notifications import (
                notify_import_needs_review,
            )

            notify_import_needs_review(self.database, job)

        if (
            job.status == "failed"
            and previous_status != "failed"
        ):
            from utils.services.import_notifications import (
                notify_import_failed,
            )

            notify_import_failed(self.database, job)


# Register task with Celery
extract_task = celery_app.register_task(ExtractRecipeTask())
