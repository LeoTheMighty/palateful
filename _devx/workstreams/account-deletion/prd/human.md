# prd — Account Deletion (human digest)

```mermaid
flowchart LR
  A[Profile → Delete account] --> B{typed DELETE?}
  B -- no --> A
  B -- yes --> C[DELETE /v1/users/me]
  C --> D{admin? / creds set?}
  D -- admin --> X1[403, nothing changed]
  D -- no creds --> X2[503, nothing changed]
  D -- ok --> E[txn: erase rows + hand over shared spaces + tombstone]
  E --> F{Auth0 delete identity}
  F -- fail --> X3[rollback → 503, nothing changed]
  F -- ok / 404 --> G[commit] --> H[purge S3 media] --> I[200 → app signs out]
```

**Why:** Apple 5.1.1(v) and Play both reject an app without in-app deletion.
Today there is only the operator script.

**The trap:** every authed request re-creates a missing user, and deleting an
Auth0 user does not kill access tokens already issued. A tombstone checked on
all three user-creating auth paths refuses any token issued before the
deletion (+1 h) — E-1 is the test that fails if that guard is missing or in
the wrong place.

**What "deleted" means (decisions D-1…D-8):**

| | |
|---|---|
| Deleted | account, profile, sign-in, solo books/pantries/lists/calendars and what is in them, chats, imports, favorites, friends, sent invitations, notifications, feedback |
| Stays with others | shared spaces (another member becomes owner) and what you added — recipes, notes, photos, items, cooking history; your plans on a shared calendar; your name in their notifications; invitations sent to you |
| Kept | file copies in versioned storage (no set date until PR #160); unlinked error/perf records ~30 d; server logs ~30 d; backups ~7 d; Firebase crash reports 90 d; the sub fingerprint; third-party copies |
| Refused | admin accounts (403); deletion when Auth0 creds are missing (503) |

**Leo must provision:** an Auth0 M2M app with `delete:users`, its id/secret
in the API task's secrets; check Apple token revocation; noncurrent-version
expiry on the photo bucket.
