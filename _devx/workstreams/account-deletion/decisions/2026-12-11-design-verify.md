---
gate: CONCERNS
status_reason: 'G-2 is ⚠️ partial (self-judged by the authoring session (no subagent tool). Code side complete; passing review also needs Leo''s M2M secret, a deployed backend and a release (Migration plan 3-4) and the Apple-revocation check.) hygiene: 1 advisory finding (ungrounded 1) — CONCERNS at most, never FAIL'
reviewer: 'devx gate coverage (design mode)'
updated: 2026-12-11
waiver: { active: false, approver: null, reason: null }
---

# Verify — _devx/workstreams/account-deletion — 2026-12-11

## Subject

`_devx/workstreams/account-deletion/design/agent.md` reviewed against `_devx/workstreams/account-deletion/prd/agent.md` (design mode; workstream `78df0d`).

## Coverage

| ID | Status | Where covered | Note |
|---|---|---|---|
| G-1 | ✅ | Design § The guard; Risks 1-2 | self-judged by the authoring session (no subagent tool). Mechanism refuses every pre-cutoff token on all three paths; the count is an outcome scored later. |
| G-2 | ⚠️ | Design § Architecture, § The screen; Migration plan 3-4 | self-judged by the authoring session (no subagent tool). Code side complete; passing review also needs Leo's M2M secret, a deployed backend and a release (Migration plan 3-4) and the Apple-revocation check. |
| G-3 | ✅ | Design § Failure handling; § Erasure step 8 | self-judged by the authoring session (no subagent tool). Success and failure audit rows give the numerator/denominator. |
| UC-1 | ✅ | Design § The screen; § Architecture | self-judged by the authoring session (no subagent tool). |
| UC-2 | ✅ | Design § Failure handling; § The screen | self-judged by the authoring session (no subagent tool). Every failure before commit rolls back; app keeps the user signed in. |
| UC-3 | ✅ | Design § Erasure steps 2, 5 | self-judged by the authoring session (no subagent tool). |
| UC-4 | ✅ | Design § The guard | self-judged by the authoring session (no subagent tool). |
| UC-5 | ✅ | Design § Failure handling (admin row) | self-judged by the authoring session (no subagent tool). |
| UC-6 | ✅ | Design § The guard (iat ≥ cutoff provisions); Data | self-judged by the authoring session (no subagent tool). Re-signup inside the 1 h window is refused by design (D-6). |
| UC-7 | ✅ | Design § Erasure step 8; § Failure handling | self-judged by the authoring session (no subagent tool). Audit rows carry ids and counts only. |
| CAP-1 | ✅ | Design § Auth0 Management client | self-judged by the authoring session (no subagent tool). |
| CAP-2 | ✅ | Design § The guard; Data (deleted_identities) | self-judged by the authoring session (no subagent tool). |
| CAP-3 | ✅ | Design § Erasure; § Media purge | self-judged by the authoring session (no subagent tool). |
| CAP-4 | ✅ | Design § The screen | self-judged by the authoring session (no subagent tool). |
| CAP-5 | ✅ | Out of scope (what is not changed); decisions D-7 | self-judged by the authoring session (no subagent tool). Policy text is an artifact of the plan; design fixes which passages change. |
| FR-1 | ✅ | Design § Interfaces | self-judged by the authoring session (no subagent tool). |
| FR-2 | ✅ | Design § Architecture; § Failure handling | self-judged by the authoring session (no subagent tool). |
| FR-3 | ✅ | Design § The guard | self-judged by the authoring session (no subagent tool). |
| FR-4 | ✅ | Design § Erasure steps 1-4, 6 | self-judged by the authoring session (no subagent tool). |
| FR-5 | ✅ | Design § Erasure steps 2, 5 | self-judged by the authoring session (no subagent tool). Calendar handover clears is_default (partial unique index). |
| FR-6 | ✅ | Design § Failure handling | self-judged by the authoring session (no subagent tool). |
| FR-7 | ✅ | Design § Auth0 Management client (get_… returns None); § Failure handling | self-judged by the authoring session (no subagent tool). |
| FR-8 | ✅ | Design § Erasure step 8; § Failure handling | self-judged by the authoring session (no subagent tool). |
| FR-9 | ✅ | Design § Media purge | self-judged by the authoring session (no subagent tool). Noncurrent versions persist until Leo's lifecycle rule — disclosed. |
| FR-10 | ✅ | Design § The screen; § Interfaces | self-judged by the authoring session (no subagent tool). |
| FR-11 | ✅ | Decisions D-3, D-7; § The screen copy | self-judged by the authoring session (no subagent tool). The screen copy and the policy state the same retention facts. |

## Extras requiring product approval

- none

## Hygiene (advisory)

Holds the verdict at CONCERNS at most; never FAILs it.

| Kind | Where | Note | By |
|---|---|---|---|
| ungrounded | _devx/workstreams/account-deletion/design/research.md | no captured research — load-bearing claims about existing code have no findings to trace to; run the Design stage's research step | cli |

## Verdict detail

- G-2 is ⚠️ partial (self-judged by the authoring session (no subagent tool). Code side complete; passing review also needs Leo's M2M secret, a deployed backend and a release (Migration plan 3-4) and the Apple-revocation check.)
- hygiene: 1 advisory finding (ungrounded 1) — CONCERNS at most, never FAIL
