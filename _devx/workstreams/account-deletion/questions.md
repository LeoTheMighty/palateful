<!-- questions.md — Account Deletion health queue. Gate concerns and parked
  questions, one `## Q-<n>: <title>` each, carrying exactly these bullets:

  Kind: gate-concern | open-question | discovered-gap | needs-revision ·
  Severity: blocking | concern (required — missing fails the parse) ·
  Blocks: gate-<prd|design|plan|evals> | phase-N | — · Origin (which run
  recorded it) · Recommendation (required when blocking) ·
  Status: open | asked | answered | resolved · Resolution

  Auto-populated — every `devx gate` run reconciles its own findings: adds,
  updates, resolves. Current-state, never a gate INPUT, ids never reused;
  hand-edits are legal. `/devx-walk` resolves one entry per invocation.
-->

## Q-1: goal-no-runnable-measure at _devx/workstreams/account-deletion/prd/agent.md:55: _devx/workstreams/account-deletion/prd/agent.md goal 'G-1' carries a number but no covering expectation names a runnable measure — add `- **Measure:** `<command>`` to one of them, or point its Verified-by at an `evals/E-*.md` manifest with a `metric` step, so `devx outcome score --run` can score it instead of asking for the figure

- **Kind:** gate-concern
- **Severity:** concern
- **Blocks:** gate-prd
- **Origin:** devx gate prd · _devx/workstreams/account-deletion/prd/agent.md
- **Recommendation:** _devx/workstreams/account-deletion/prd/agent.md goal 'G-1' carries a number but no covering expectation names a runnable measure — add `- **Measure:** `<command>`` to one of them, or point its Verified-by at an `evals/E-*.md` manifest with a `metric` step, so `devx outcome score --run` can score it instead of asking for the figure
- **Status:** open
- **Resolution:** —

---

## Q-2: goal-no-runnable-measure at _devx/workstreams/account-deletion/prd/agent.md:59: _devx/workstreams/account-deletion/prd/agent.md goal 'G-2' carries a number but no covering expectation names a runnable measure — add `- **Measure:** `<command>`` to one of them, or point its Verified-by at an `evals/E-*.md` manifest with a `metric` step, so `devx outcome score --run` can score it instead of asking for the figure

- **Kind:** gate-concern
- **Severity:** concern
- **Blocks:** gate-prd
- **Origin:** devx gate prd · _devx/workstreams/account-deletion/prd/agent.md
- **Recommendation:** _devx/workstreams/account-deletion/prd/agent.md goal 'G-2' carries a number but no covering expectation names a runnable measure — add `- **Measure:** `<command>`` to one of them, or point its Verified-by at an `evals/E-*.md` manifest with a `metric` step, so `devx outcome score --run` can score it instead of asking for the figure
- **Status:** open
- **Resolution:** —

---

## Q-3: goal-no-runnable-measure at _devx/workstreams/account-deletion/prd/agent.md:62: _devx/workstreams/account-deletion/prd/agent.md goal 'G-3' carries a number but no covering expectation names a runnable measure — add `- **Measure:** `<command>`` to one of them, or point its Verified-by at an `evals/E-*.md` manifest with a `metric` step, so `devx outcome score --run` can score it instead of asking for the figure

- **Kind:** gate-concern
- **Severity:** concern
- **Blocks:** gate-prd
- **Origin:** devx gate prd · _devx/workstreams/account-deletion/prd/agent.md
- **Recommendation:** _devx/workstreams/account-deletion/prd/agent.md goal 'G-3' carries a number but no covering expectation names a runnable measure — add `- **Measure:** `<command>`` to one of them, or point its Verified-by at an `evals/E-*.md` manifest with a `metric` step, so `devx outcome score --run` can score it instead of asking for the figure
- **Status:** open
- **Resolution:** —

---

## Q-4: G-2 coverage

- **Kind:** gate-concern
- **Severity:** concern
- **Blocks:** gate-design
- **Origin:** devx gate coverage · _devx/workstreams/account-deletion/design/agent.md
- **Recommendation:** G-2 is ⚠️ partial (self-judged by the authoring session (no subagent tool). Code side complete; Leo's M2M secret exists (2026-12-16, D-9); passing review also needs the merge's deploy and a release (Migration plan 3-4) and the Apple-revocation check.)
- **Status:** open
- **Resolution:** —

---

## Q-5: hygiene ungrounded · _devx/workstreams/account-deletion/design/research.md

- **Kind:** gate-concern
- **Severity:** concern
- **Blocks:** gate-design
- **Origin:** devx gate coverage · _devx/workstreams/account-deletion/design/agent.md
- **Recommendation:** no captured research — load-bearing claims about existing code have no findings to trace to; run the Design stage's research step
- **Status:** resolved
- **Resolution:** _devx/workstreams/account-deletion/decisions/2026-12-11-design-verify.md

---

## Q-6: E-5 A new blocking foreign key fails the build, not a deletion

- **Kind:** gate-concern
- **Severity:** concern
- **Blocks:** gate-evals
- **Origin:** devx gate evals · _devx/workstreams/account-deletion/expectations.md
- **Recommendation:** E-5 expected RED but 'python3 ../../tools/api-pytest-targeted.py tests/test_account_erasure.py' exited 0 — the artifact does not test the missing behavior
- **Status:** resolved
- **Resolution:** _devx/workstreams/account-deletion/evals/RED-report.md

---

## Q-7: E-9 Re-signup after the guard window gets a fresh account

- **Kind:** gate-concern
- **Severity:** concern
- **Blocks:** gate-evals
- **Origin:** devx gate evals · _devx/workstreams/account-deletion/expectations.md
- **Recommendation:** E-9 expected RED but 'python3 ../../tools/api-pytest-targeted.py tests/test_account_deletion_reprovision.py' exited 0 — the artifact does not test the missing behavior
- **Status:** resolved
- **Resolution:** _devx/workstreams/account-deletion/evals/RED-report.md

---

## Q-8: E-8 Media for deleted content is purged after commit

- **Kind:** gate-concern
- **Severity:** concern
- **Blocks:** gate-evals
- **Origin:** devx gate evals · _devx/workstreams/account-deletion/expectations.md
- **Recommendation:** E-8 expected RED but 'python3 ../../tools/api-pytest-targeted.py tests/test_account_deletion_endpoint.py' exited 0 — the artifact does not test the missing behavior
- **Status:** resolved
- **Resolution:** _devx/workstreams/account-deletion/evals/RED-report.md

---

## Q-9: E-5 A new blocking foreign key fails the build, not a deletion

- **Kind:** gate-concern
- **Severity:** concern
- **Blocks:** gate-evals
- **Origin:** devx gate evals · _devx/workstreams/account-deletion/expectations.md
- **Recommendation:** E-5 expected RED but 'python3 ../../tools/api-pytest-targeted.py tests/test_account_erasure.py' exited 0 — the artifact does not test the missing behavior
- **Status:** open
- **Resolution:** —

---

## Q-10: E-8 Media for deleted content is purged after commit

- **Kind:** gate-concern
- **Severity:** concern
- **Blocks:** gate-evals
- **Origin:** devx gate evals · _devx/workstreams/account-deletion/expectations.md
- **Recommendation:** E-8 expected RED but 'python3 ../../tools/api-pytest-targeted.py tests/test_account_deletion_endpoint.py' exited 0 — the artifact does not test the missing behavior
- **Status:** open
- **Resolution:** —

---

## Q-11: E-9 Re-signup after the guard window gets a fresh account

- **Kind:** gate-concern
- **Severity:** concern
- **Blocks:** gate-evals
- **Origin:** devx gate evals · _devx/workstreams/account-deletion/expectations.md
- **Recommendation:** E-9 expected RED but 'python3 ../../tools/api-pytest-targeted.py tests/test_account_deletion_reprovision.py' exited 0 — the artifact does not test the missing behavior
- **Status:** open
- **Resolution:** —

---
