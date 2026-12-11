"""Create recipe endpoint."""

from datetime import datetime
from decimal import Decimal

from pydantic import BaseModel
from utils.api.endpoint import APIException, AsyncEndpoint, success
from utils.classes.error_code import ErrorCode
from utils.models.ingredient import Ingredient
from utils.models.recipe import Recipe
from utils.models.recipe_book import RecipeBook
from utils.models.recipe_book_user import RecipeBookUser
from utils.models.recipe_ingredient import RecipeIngredient
from utils.models.recipe_step import RecipeStep
from utils.models.user import User
from utils.services.ai_consent import ai_consent_scope
from utils.services.units import normalize_unit_display
from utils.services.units.conversion import normalize_quantity


class CreateRecipe(AsyncEndpoint):
    """Create a new recipe."""

    async def execute(self, book_id: str, params: "CreateRecipe.Params"):
        """
        Create a new recipe in a recipe book.

        Args:
            book_id: The recipe book's ID
            params: Recipe creation parameters

        Returns:
            Created recipe data
        """
        user: User = self.user

        # Check access - must be owner or editor
        membership = await self.database.find_by(
            RecipeBookUser,
            user_id=user.id,
            recipe_book_id=book_id
        )
        if not membership or membership.role not in ("owner", "editor"):
            raise APIException(
                status_code=403,
                detail="You don't have permission to add recipes to this book",
                code=ErrorCode.RECIPE_BOOK_ACCESS_DENIED
            )

        # Verify recipe book exists
        recipe_book = await self.database.find_by(RecipeBook, id=book_id)
        if not recipe_book:
            raise APIException(
                status_code=404,
                detail=f"Recipe book with ID '{book_id}' not found",
                code=ErrorCode.RECIPE_BOOK_NOT_FOUND
            )

        # Create recipe
        recipe = Recipe(
            name=params.name,
            description=params.description,
            instructions=params.instructions,
            servings=params.servings or 1,
            prep_time=params.prep_time,
            cook_time=params.cook_time,
            image_url=params.image_url,
            source_url=params.source_url,
            tags=params.tags or [],
            recipe_book_id=book_id
        )
        await self.database.create(recipe)

        # Assign vibes and generate embedding for semantic search (non-blocking)
        from api.v1.search.generate_recipe_embedding import (
            assign_vibes_for_recipe,
            generate_recipe_embedding,
        )
        # aicns1: both calls send the recipe's name, description and tags to
        # OpenAI. Without consent the recipe saves with no vibes and no
        # embedding; lexical search still finds it.
        with ai_consent_scope(user) as ai_allowed:
            if ai_allowed:
                primary_vibe, secondary_vibe = await assign_vibes_for_recipe(
                    recipe.name, recipe.description
                )
                recipe.primary_vibe = primary_vibe
                recipe.secondary_vibe = secondary_vibe

                embedding = await generate_recipe_embedding(
                    recipe.name, recipe.description, recipe.tags, primary_vibe
                )
                if embedding is not None:
                    recipe.embedding = embedding
        await self.database.db.commit()

        # Create recipe ingredients. Input accepts either `ingredient_id`
        # (look up existing row) or `name` (create a fresh row). No
        # find-or-create: per epic-ingredients-string-simplification the
        # ingredients table is a bag of rows with no cross-recipe identity.
        ingredient_responses = []
        for idx, ing_input in enumerate(params.ingredients):
            if ing_input.ingredient_id:
                ingredient = await self.database.find_by(
                    Ingredient, id=ing_input.ingredient_id
                )
                if not ingredient:
                    raise APIException(
                        status_code=400,
                        detail=f"Ingredient with ID '{ing_input.ingredient_id}' not found",
                        code=ErrorCode.INGREDIENT_NOT_FOUND,
                    )
            elif ing_input.name and ing_input.name.strip():
                canonical = ing_input.name.strip().lower()
                ingredient = Ingredient(canonical_name=canonical)
                self.database.db.add(ingredient)
                await self.database.db.flush()
            else:
                raise APIException(
                    status_code=400,
                    detail="Each ingredient must include either ingredient_id or a non-empty name",
                    code=ErrorCode.INGREDIENT_INPUT_REQUIRED,
                )

            quantity = ing_input.quantity if ing_input.quantity is not None else Decimal("0")
            # Coerce LLM/user freeform unit to canonical (riip-2).
            # `normalize_unit_display` stays sync (worker contract) and
            # hits a pre-warmed module cache — safe to pass the async
            # session since the cache-miss path is never reached in a
            # healthy API process.
            unit = normalize_unit_display(
                ing_input.unit or "",
                self.database.db,
                context={"path": "create_recipe"},
            ) or ""

            # Normalize quantity
            try:
                normalized = normalize_quantity(float(quantity), unit)
                quantity_normalized = Decimal(str(normalized.quantity_normalized))
                unit_normalized = normalized.unit_normalized
            except Exception:
                # If normalization fails, use display values
                quantity_normalized = quantity
                unit_normalized = unit

            recipe_ingredient = RecipeIngredient(
                recipe_id=recipe.id,
                ingredient_id=str(ingredient.id),
                quantity_display=quantity,
                unit_display=unit,
                quantity_normalized=quantity_normalized,
                unit_normalized=unit_normalized,
                notes=ing_input.notes,
                is_optional=ing_input.is_optional,
                order_index=idx
            )
            await self.database.create(recipe_ingredient)

            ingredient_responses.append(
                CreateRecipe.IngredientResponse(
                    # `RecipeIngredient` is a join table: composite PK
                    # (recipe_id, ingredient_id), no `id` column. Surface the
                    # ingredient id, exactly as update_recipe.py:295 does —
                    # reading `.id` here 500'd every manual creation (recid500).
                    id=str(recipe_ingredient.ingredient_id),
                    ingredient=CreateRecipe.IngredientSummary(
                        id=str(ingredient.id),
                        canonical_name=ingredient.canonical_name,
                        category=None,
                    ),
                    quantity_display=recipe_ingredient.quantity_display,
                    unit_display=recipe_ingredient.unit_display,
                    notes=recipe_ingredient.notes,
                    is_optional=recipe_ingredient.is_optional,
                    order_index=recipe_ingredient.order_index
                )
            )

        # Create recipe steps
        step_responses = []
        for idx, step_input in enumerate(params.steps):
            step = RecipeStep(
                recipe_id=recipe.id,
                step_number=step_input.step_number if step_input.step_number is not None else idx + 1,
                instruction=step_input.instruction,
                active_time_minutes=step_input.active_time_minutes,
                timers=step_input.timers,
                wait_time_minutes=step_input.wait_time_minutes,
                wait_type=step_input.wait_type,
                can_prep_ahead=step_input.can_prep_ahead,
                is_optional=step_input.is_optional,
            )
            await self.database.create(step)
            step_responses.append(
                CreateRecipe.StepResponse(
                    id=str(step.id),
                    step_number=step.step_number,
                    instruction=step.instruction,
                    active_time_minutes=step.active_time_minutes,
                    timers=step.timers,
                    wait_time_minutes=step.wait_time_minutes,
                    wait_type=step.wait_type,
                    can_prep_ahead=step.can_prep_ahead,
                    is_optional=step.is_optional,
                )
            )

        return success(
            data=CreateRecipe.Response(
                id=str(recipe.id),
                name=recipe.name,
                description=recipe.description,
                instructions=recipe.instructions,
                servings=recipe.servings,
                prep_time=recipe.prep_time,
                cook_time=recipe.cook_time,
                image_url=recipe.image_url,
                source_url=recipe.source_url,
                tags=recipe.tags or [],
                primary_vibe=recipe.primary_vibe,
                secondary_vibe=recipe.secondary_vibe,
                ingredients=ingredient_responses,
                steps=step_responses,
                created_at=recipe.created_at,
                updated_at=recipe.updated_at
            ),
            status=201
        )

    class IngredientInput(BaseModel):
        # Either `ingredient_id` (canonical UUID) OR a free-text `name`
        # (find-or-create on `canonical_name`, marked `pending_review`).
        # At least one is required — enforced in `execute()` so the error
        # can carry a structured `ErrorCode`.
        ingredient_id: str | None = None
        name: str | None = None
        quantity: Decimal | None = None
        unit: str | None = None
        notes: str | None = None
        is_optional: bool = False

    class StepInput(BaseModel):
        step_number: int | None = None
        instruction: str
        active_time_minutes: int | None = None
        timers: list[dict] | None = None
        wait_time_minutes: int | None = None
        wait_type: str | None = None
        can_prep_ahead: bool = False
        is_optional: bool = False

    class Params(BaseModel):
        name: str
        description: str | None = None
        instructions: str | None = None
        servings: int | None = 1
        prep_time: int | None = None
        cook_time: int | None = None
        image_url: str | None = None
        source_url: str | None = None
        tags: list[str] = []
        ingredients: list["CreateRecipe.IngredientInput"] = []
        steps: list["CreateRecipe.StepInput"] = []

    class IngredientSummary(BaseModel):
        id: str
        canonical_name: str
        category: str | None = None

    class IngredientResponse(BaseModel):
        id: str
        ingredient: "CreateRecipe.IngredientSummary"
        quantity_display: Decimal
        unit_display: str
        notes: str | None = None
        is_optional: bool = False
        order_index: int = 0

    class StepResponse(BaseModel):
        id: str
        step_number: int
        instruction: str
        active_time_minutes: int | None = None
        timers: list[dict] | None = None
        wait_time_minutes: int | None = None
        wait_type: str | None = None
        can_prep_ahead: bool = False
        is_optional: bool = False

    class Response(BaseModel):
        id: str
        name: str
        description: str | None = None
        instructions: str | None = None
        servings: int = 1
        prep_time: int | None = None
        cook_time: int | None = None
        image_url: str | None = None
        source_url: str | None = None
        tags: list[str] = []
        primary_vibe: str | None = None
        secondary_vibe: str | None = None
        ingredients: list["CreateRecipe.IngredientResponse"] = []
        steps: list["CreateRecipe.StepResponse"] = []
        created_at: datetime
        updated_at: datetime
