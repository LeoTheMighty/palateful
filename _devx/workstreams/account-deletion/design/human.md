# design — Account Deletion (human digest)

```mermaid
sequenceDiagram
  participant App
  participant API as DELETE /v1/users/me
  participant DB as Postgres (one txn)
  participant A0 as Auth0 Mgmt API
  App->>API: {"confirmation":"DELETE"}
  API->>DB: lock user · plan spaces · clear blocking FKs
  API->>DB: delete solo spaces · hand over shared · reassign events
  API->>DB: delete user · upsert tombstone (sha256(sub), now+1h) · audit
  API->>A0: DELETE /api/v2/users/{sub}
  alt 204 / 404
    API->>DB: COMMIT
    API-->>App: 200 → endSession → /login
    API-)API: background: purge S3 prefixes
  else error / timeout
    API->>DB: ROLLBACK (+ failure audit)
    API-->>App: 503, nothing deleted
  end
```

**Guard:** every user-creating auth path does *lookup → tombstone check →
create-if-missing*. The check must come after the lookup: the tombstone and
the row delete commit together, so a lookup that saw the row gone is always
followed by a check that sees the tombstone.

**Blocking FKs cleared first:** `meal_recipes.recipe_id`,
`cooking_logs.recipe_id`, `cooking_logs.pantry_id`, `meal_events.calendar_id`,
`meal_recurrence_rules.calendar_id`, `ingredients.submitted_by_id`. A schema
test fails when a new one appears.

**New:** `deleted_identities` table, `services/api/src/account_deletion/`,
5 error codes (45–49), `DeleteAccountScreen` at `/profile/delete-account`.

**Live on merge:** Leo added the M2M keys to the `auth0` secret on
2026-12-16, and this PR adds the three `AUTH0_MGMT_*` task-definition lines,
so the endpoint works as soon as the merge deploys (D-9). With them unset (dev,
local) it answers 503 and the app says deletion isn't available and nothing
was deleted.
