# Expectations — Account Deletion

<!-- Gate 1 input. EARS: "When .+, the system SHALL .+". -->

## E-1: A still-valid token never recreates a deleted user

- **Priority:** P0
- **Covers:** `G-1, UC-4, CAP-2, FR-2, FR-3`
- **Trigger:** after a deletion commits, a request carrying an access token for the deleted `sub` with `iat` before the cutoff reaches `get_current_user`, `get_current_user_async` or the MCP authenticator — including the interleaving where the deletion commits between the guard query and the user lookup
- **Expectation (EARS):** When a token for a deleted identity issued before its tombstone cutoff authenticates on any user-creating path, the system SHALL answer 401 `ACCOUNT_DELETED` and write no `users`, `calendars` or `recipe_books` row.
- **Threshold:** 3 of 3 auth paths refuse; `users` rows for that `auth0_id` = 0 after each; the injected-interleaving case also refuses (a guard placed before the lookup fails this test)
- **Verified by:** `services/api/tests/test_account_deletion_reprovision.py`

## E-2: Deletion removes the account and the identity together

- **Priority:** P0
- **Covers:** `G-2, G-3, UC-1, UC-7, CAP-1, FR-1, FR-2, FR-8`
- **Trigger:** `DELETE /v1/users/me` with `{"confirmation": "DELETE"}` from a non-admin user, Auth0 Management API answering 204 (and, separately, 404)
- **Expectation (EARS):** When a non-admin user confirms deletion and Auth0 deletes the identity, the system SHALL delete the user row, write a tombstone and one `AccountDeletionAudit` row without email or name, and answer 200.
- **Threshold:** Auth0 DELETE called exactly once with the user's `auth0_id`; `users` row count for the id = 0; tombstone count = 1; audit row message contains neither the email nor the name
- **Verified by:** `services/api/tests/test_account_deletion_endpoint.py`

## E-3: A deletion that cannot finish changes nothing

- **Priority:** P0
- **Covers:** `UC-2, UC-5, FR-2, FR-6, FR-7`
- **Trigger:** Auth0 Management API errors or times out; Management credentials unset; caller is an admin; confirmation is not `DELETE`
- **Expectation (EARS):** When the identity cannot be deleted, the credentials are absent, the caller is an admin or the confirmation is wrong, the system SHALL leave every table unchanged and answer 503, 503, 403 or 400 respectively.
- **Threshold:** row counts of every table identical before and after in all four cases; Auth0 never called in the unset / admin / wrong-confirmation cases
- **Verified by:** `services/api/tests/test_account_deletion_endpoint.py`

## E-4: Solo spaces go, shared spaces stay with a new owner

- **Priority:** P0
- **Covers:** `UC-3, CAP-3, FR-4, FR-5`
- **Trigger:** a seeded household on a real Postgres schema: the user solely owns a book (recipes, a meal, a cooking log), a pantry and a calendar with events; owns a shared book, list and calendar with an active second member who also has events and a meal using the user's solo recipe; plus a chat, telemetry rows and an error_logs row
- **Expectation (EARS):** When the user's data is erased, the system SHALL delete every solo space with its contents, keep every shared space with the earliest other active member as owner and the user's events reassigned to the calendar owner, and leave the other member's own rows intact.
- **Threshold:** 0 rows remain in solo spaces; 3 of 3 shared spaces survive with the second member as owner; 0 of the second member's own rows deleted; latency rows and error_logs rows for the user have `user_id` NULL
- **Verified by:** `services/api/tests/test_account_erasure.py`

## E-5: A new blocking foreign key fails the build, not a deletion

- **Priority:** P1
- **Covers:** `CAP-3, FR-4`
- **Trigger:** the model metadata gains a `NO ACTION`/`RESTRICT` foreign key into a table the erasure deletes from that the erasure does not handle by name
- **Expectation (EARS):** When the schema has a blocking foreign key into an erased table that the erasure does not name, the system SHALL fail the schema-guard test listing that key.
- **Threshold:** the guard enumerates every FK into the erased tables from `Base.metadata` and fails on ≥ 1 unhandled blocking key; a negative control with an injected key fails it
- **Verified by:** `services/api/tests/test_account_erasure.py`

## E-6: The in-app entry point cannot be hit by accident

- **Priority:** P0
- **Covers:** `G-2, UC-1, UC-2, CAP-4, FR-10`
- **Trigger:** a signed-in user on the profile screen; the delete screen with nothing / a wrong word / `DELETE` typed; API answering 200, 503 `ACCOUNT_DELETION_UNAVAILABLE`, and a network error
- **Expectation (EARS):** When the user opens Delete account, the system SHALL keep the destructive button disabled until `DELETE` is typed, send exactly one deletion request per confirmation, sign the user out to the login screen on success, and keep them signed in with the reason shown on failure.
- **Threshold:** entry reachable from Profile; 0 API calls before `DELETE` is typed; exactly 1 call after a double-tap; success → logout called and route `/login`; failure → logout not called, error text visible
- **Verified by:** `app/test/features/profile/delete_account_screen_test.dart`

## E-7: The privacy policy says what the code does

- **Priority:** P1
- **Covers:** `CAP-5, FR-11`
- **Trigger:** `app/web/privacy.html` after this workstream
- **Expectation (EARS):** When the privacy policy is read, the system SHALL describe the in-app deletion path, AI chats as stored until deleted, and diagnostics as linked to the account, and SHALL NOT claim chats are not persisted or diagnostics are not per-person.
- **Threshold:** 3 required phrases present, 2 forbidden phrases absent
- **Verified by:** `_devx/workstreams/account-deletion/evals/E-7_privacy_claims.sh`

## E-8: Media for deleted content is purged after commit

- **Priority:** P1
- **Covers:** `CAP-3, FR-9`
- **Trigger:** a deletion that removes recipes with photos, with S3 answering normally and, separately, failing
- **Expectation (EARS):** When a deletion commits, the system SHALL delete the user's upload, result, manifest and import prefixes and the photo prefix of each deleted recipe, and when that purge fails SHALL keep the account deleted and write one `AccountDeletionMediaPurge` audit row.
- **Threshold:** exactly the expected prefixes listed and deleted; a surviving shared recipe's photo prefix is never touched; on S3 failure response is still 200 and 1 audit row exists
- **Verified by:** `services/api/tests/test_account_deletion_endpoint.py`

## E-9: Re-signup after the guard window gets a fresh account

- **Priority:** P2
- **Covers:** `UC-6, FR-3`
- **Trigger:** a token for a tombstoned `sub` with `iat` after the cutoff
- **Expectation (EARS):** When a deleted identity signs in again after the guard window, the system SHALL provision a new, empty account.
- **Threshold:** 1 new `users` row with a different id from the deleted one; 0 recipes in it beyond the starter book
- **Verified by:** `services/api/tests/test_account_deletion_reprovision.py`
