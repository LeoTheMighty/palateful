"""Purge a deleted account's S3 objects after the deletion commits (FR-9).

Runs as a FastAPI background task, after the response: S3 cannot roll back,
so purging before the commit could delete the photos of an account whose
deletion then failed. What it deletes, by key prefix (the layouts are set by
the upload endpoints — see design/research.md RQ4):

* parser inputs: `uploads/{user}/` and `recipe-photos/{user}/{recipe}/` for
  each recipe the deletion removed — never a whole `recipe-photos/{user}/`,
  because photos on recipes in shared books that survive stay with them;
* parser outputs: `results/{user}/`, `manifests/{user}/`;
* imports: `imports/{user}/` (also expires on its own after 30 days in prod).

A bucket whose setting is empty (local, tests) is skipped. A failure never
undoes the deletion; it writes one `AccountDeletionMediaPurge` audit row
naming the prefixes so an operator can finish the job.

`parser_inputs` is versioned with no noncurrent-version expiry, so a deleted
photo's previous version persists until Leo adds one (MANUAL.md).
"""

from __future__ import annotations

import json
import logging

logger = logging.getLogger(__name__)


def _s3_client():  # pragma: no cover — boto3 client construction; faked in tests
    import boto3
    from config import settings

    return boto3.client("s3", region_name=settings.aws_region)


def media_prefixes(user_id, recipe_ids) -> list[tuple[str, str]]:
    from config import settings

    u = str(user_id)
    inputs, outputs = settings.parser_inputs_bucket, settings.parser_outputs_bucket
    targets = [(inputs, f"uploads/{u}/")]
    targets += [(inputs, f"recipe-photos/{u}/{recipe_id}/") for recipe_id in recipe_ids]
    targets += [
        (outputs, f"results/{u}/"),
        (outputs, f"manifests/{u}/"),
        (settings.s3_imports_bucket, f"imports/{u}/"),
    ]
    return [(bucket, prefix) for bucket, prefix in targets if bucket]


def _delete_prefix(s3, bucket: str, prefix: str) -> None:
    token = None
    while True:
        kwargs = {"Bucket": bucket, "Prefix": prefix}
        if token:
            kwargs["ContinuationToken"] = token
        page = s3.list_objects_v2(**kwargs)
        keys = [{"Key": obj["Key"]} for obj in page.get("Contents", [])]
        if keys:
            s3.delete_objects(Bucket=bucket, Delete={"Objects": keys, "Quiet": True})
        if not page.get("IsTruncated"):
            return
        token = page["NextContinuationToken"]


def purge_user_media(user_id, recipe_ids) -> list[str]:
    """Delete the account's objects. Returns the prefixes purged ([] on a
    failure, which is recorded instead of raised)."""
    targets = media_prefixes(user_id, recipe_ids)
    if not targets:
        return []
    try:
        s3 = _s3_client()
        for bucket, prefix in targets:
            _delete_prefix(s3, bucket, prefix)
    except Exception as exc:
        logger.exception("account deletion media purge failed for %s", user_id)
        record_purge_failure(
            user_id=user_id,
            prefixes=[f"{bucket}/{prefix}" for bucket, prefix in targets],
            error=exc,
        )
        return []
    return [prefix for _, prefix in targets]


def record_purge_failure(*, user_id, prefixes, error, database_factory=None) -> None:
    """One `service='audit'` row; `user_id` NULL, the deleted id in the
    message (the account no longer exists to link to)."""
    from utils.models.error_log import ErrorLog
    from utils.services.database import Database

    database = (database_factory or Database)()
    try:
        database.create(ErrorLog(
            service="audit",
            error_type="AccountDeletionMediaPurge",
            error_message=json.dumps({
                "deleted_user_id": str(user_id),
                "prefixes": prefixes,
                "error": type(error).__name__,
            }),
            user_id=None,
        ))
    finally:
        database.close()
