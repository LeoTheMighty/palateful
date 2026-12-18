"""Self-service account deletion (workstream account-deletion, plan 78df0d).

* `guard` — refuses a token for a deleted identity on every user-creating
  auth path (FR-3).
* `erasure` — the deletion transaction's body (FR-4, FR-5, FR-8).
* `auth0_management` — deletes the Auth0 identity (FR-2, FR-7).
* `media` — purges the user's S3 objects after commit (FR-9).

Design: `_devx/workstreams/account-deletion/design/agent.md`.
"""
