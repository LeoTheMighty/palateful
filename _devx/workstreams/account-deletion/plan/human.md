# plan — Account Deletion (human digest)

```mermaid
flowchart LR
  P1[1 · tombstone + guard<br/>E-1 E-9] --> P2[2 · erasure<br/>E-4 E-5]
  P2 --> P3[3 · endpoint + Auth0 + media<br/>E-2 E-3 E-8]
  P3 --> P4[4 · app screen<br/>E-6]
  P3 --> P5[5 · privacy + docs<br/>E-7]
```

The guard ships before anything can delete, so no ordering of merges can
open the re-provisioning hole. Leo added the M2M secret on 2026-12-16 and
the PR carries the task-definition lines, so the endpoint is live on merge (D-9). All five phases go out as separate commits in one PR
against `main` (the request asks for one PR, not merged).

Riskiest phase: **2** — erasure is the only step that cannot be rolled back
once it runs in prod; it is proven on a real Postgres schema (E-4) before the
endpoint exists.
