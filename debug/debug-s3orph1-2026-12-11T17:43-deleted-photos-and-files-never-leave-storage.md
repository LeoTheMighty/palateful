---
hash: s3orph1
type: debug
created: 2026-12-11T17:43:00-07:00
title: Deleted recipe photos and OCR files never leave S3, and the account purge misses some
from: dev/dev-pvpol1-2026-12-11T13:00-privacy-policy-v1-1.md
status: ready
owner: unassigned
branch: unassigned
---

## Goal

When a photo leaves the app, whether it was replaced, its recipe or book was
deleted, or the account was deleted, its file leaves our storage on a known
schedule. Privacy policy v1.1 (PR #158, §4 and §7) can then drop its "no
set date" clause.

## What the code does (read 2026-12-11)

1. **In normal use, nothing deletes an S3 object.** A grep for
   `delete_object` in `services` and `libraries` on `origin/main` finds
   nothing outside account deletion. Photo keys are unique per upload
   (`recipe/get_photo_upload_url.py:70`,
   `services/recipe_image_promotion.py:60`), so replacing a photo leaves
   the old object as a current version. Deleting a recipe archives the row
   (`delete_recipe.py:51`), and deleting a book cascades the rows
   (`delete_recipe_book.py:64`). Neither touches S3.
2. **The account purge misses photos of recipes that were already gone.**
   `account_deletion/media.py:37-49` (PR #152) purges
   `recipe-photos/{user}/{recipe}/` only for `erasure.deleted_recipe_ids`,
   which are the recipes in books deleted *now* (`erasure.py:289-296`). A
   book deleted earlier took its recipe rows with it, so its photos'
   prefixes are never listed.
3. **A failed purge is never retried.** The purge is a background task
   after the commit (`delete_account.py:86-90`). On any exception it writes
   one `AccountDeletionMediaPurge` audit row and returns (`media.py:67-85`).
   No code reads that row (an operator would have to query for it), and `cleanup_error_logs` deletes it after 30
   days. Objects the purge never delete-marked are current versions, so
   PR #160's noncurrent expiry never touches them.
4. The API role has no `s3:DeleteObjectVersion`
   (`terraform/modules/iam/main.tf:262,294`). Deletion therefore relies on
   delete markers plus PR #160's lifecycle, never on removing versions.

## Acceptance criteria

- [ ] Repro tests for points 1–3 (moto or the existing S3 fake): replace a
      photo; delete a book, then delete the account; make the purge raise.
      In each, assert the object is still current.
- [ ] Fix:
  - delete or delete-mark the old object when a photo is replaced, and when
    a recipe or book is deleted (decide with `softdel1`: an archived
    recipe's photo may need to wait for the purge);
  - make the account purge cover `recipe-photos/{user}/` minus recipes that
    survive in shared books;
  - retry a failed purge from a durable record, not one that expires in 30
    days.
- [ ] Then `app/web/privacy.html` §4 and §7, `delete-account.html`,
      `ANDROID.md` Block 4, `docs/PRIVACY_POLICY_CLAIMS.md` rows 4.9 and
      7.6, and the in-app screen's claims table
      (`_devx/workstreams/account-deletion/decisions/2026-12-11-screen-copy-claims.md`)
      drop the "no set date" clause together.

## Status log

- 2026-12-11T17:43 — filed by pvpol1. The account-deletion session's correction 4 (purge without `VersionId`, no prod lifecycle, no `DeleteObjectVersion`) led here. Points 1–3 are new. Policy v1.1 now discloses all three.
- 2026-12-18 — pvpol1 refresh: #160 is merged (`991c2b74`) and applied, so a *successful* purge's copies now expire after 30 days. Two more facts for whoever fixes point 3: (a) `media.py:61` calls `delete_objects` with `Quiet: True` and never reads the response, so a per-key failure leaves that object current and writes no `AccountDeletionMediaPurge` row; (b) `media.py:18-19`'s docstring still says `parser_inputs` has no noncurrent-version expiry, which #160 made stale.
