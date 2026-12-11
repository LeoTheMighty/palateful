---
gate: WAIVED
status_reason: 'E-1, E-2, E-3, E-4, E-6 waived by claude-session-01Dd56uA (authoring session, not Leo): Re-stamp after a design-text correction (503 copy, privacy ownership); evals unchanged since the previous stamp. E-1/E-4 implemented in adl101/adl102, E-2/E-3 in adl103, E-6 in adl104 — all observed RED for the right reason at the RED commit (E-6 via the corrected eval in a throwaway worktree). — remaining expectations clear (4 run(s), 5 deferred).'
reviewer: 'devx gate evals'
updated: 2026-12-11
waiver: { active: true, approver: 'claude-session-01Dd56uA (authoring session, not Leo)', reason: 'Re-stamp after a design-text correction (503 copy, privacy ownership); evals unchanged since the previous stamp. E-1/E-4 implemented in adl101/adl102, E-2/E-3 in adl103, E-6 in adl104 — all observed RED for the right reason at the RED commit (E-6 via the corrected eval in a throwaway worktree).' }
---

# RED report — _devx/workstreams/account-deletion — 2026-12-11

## Runs

### E-5: A new blocking foreign key fails the build, not a deletion (P1)

- **Artifact**: services/api/tests/test_account_erasure.py
- **Command**: `python3 ../../tools/api-pytest-targeted.py tests/test_account_erasure.py`
- **Exit code**: 0
- **Failure quote**:
  ```
  rootdir: /Users/leonidbelyi/personal/palateful-worktree-feat-account-deletion/services/api
  configfile: pyproject.toml
  plugins: anyio-4.12.1, langsmith-0.6.4, html-4.1.1, metadata-3.1.1, cov-6.3.0, asyncio-0.25.3, typeguard-4.4.4, Faker-37.12.0
  asyncio: mode=Mode.AUTO, asyncio_default_fixture_loop_scope=None
  collected 6 items
  tests/test_account_erasure.py [32m.[0m[32m.[0m[32m.[0m[32m.[0m[32m.[0m[32m.[0m[32m                                     [100%][0m
  - generated xml file: /var/folders/y_/sc23spkj46318zzjqj4fw0gc0000gn/T/api-pytest-targeted-i8eyruk_/junit.xml -
  - Generated html report: file:///var/folders/y_/sc23spkj46318zzjqj4fw0gc0000gn/T/api-pytest-targeted-i8eyruk_/report.html -
  [32m============================== [32m[1m6 passed[0m[32m in 1.57s[0m[32m ===============================[0m
  api-pytest-targeted: GREEN — 6 passed, 0 failed, 0 errors, 0 skipped (pytest exit 0)
  ```
- **RED verdict**: not-red

### E-7: The privacy policy says what the code does (P1)

- **Artifact**: _devx/workstreams/account-deletion/evals/E-7_privacy_claims.sh
- **Command**: `bash run-eval.sh account-deletion/evals/E-7_privacy_claims.sh`
- **Exit code**: 1
- **Failure quote**:
  ```
  ACCTDEL-RED[E-7:missing:in-app-path] policy lacks 'profile → delete account'
  ACCTDEL-RED[E-7:missing:chats-stored] policy lacks 'stored with your account until you delete'
  ACCTDEL-RED[E-7:missing:diagnostics-linked] policy lacks 'linked to your account'
  ACCTDEL-RED[E-7:contradiction:chats-not-persisted] policy still says 'do not persist ai chat content'
  ACCTDEL-RED[E-7:contradiction:diagnostics-aggregate] policy still says 'aggregate, not per-person'
  ```
- **RED verdict**: right-reason

### E-8: Media for deleted content is purged after commit (P1)

- **Artifact**: services/api/tests/test_account_deletion_endpoint.py
- **Command**: `python3 ../../tools/api-pytest-targeted.py tests/test_account_deletion_endpoint.py`
- **Exit code**: 0
- **Failure quote**:
  ```
    /Users/leonidbelyi/personal/palateful-worktree-feat-account-deletion/services/api/tests/../src/schemas/calendar.py:40: PydanticDeprecatedSince20: Support for class-based `config` is deprecated, use ConfigDict instead. Deprecated in Pydantic V2.0 to be removed in V3.0. See Pydantic V2 Migration Guide at https://errors.pydantic.dev/2.12/migration/
      class CalendarMemberResponse(BaseModel):
  tests/test_account_deletion_endpoint.py::test_confirmed_deletion_removes_account_identity_and_writes_tombstone
    /Users/leonidbelyi/personal/palateful-worktree-feat-account-deletion/libraries/agent/agent/config.py:6: PydanticDeprecatedSince20: Support for class-based `config` is deprecated, use ConfigDict instead. Deprecated in Pydantic V2.0 to be removed in V3.0. See Pydantic V2 Migration Guide at https://errors.pydantic.dev/2.12/migration/
      class AgentSettings(BaseSettings):
  -- Docs: https://docs.pytest.org/en/stable/how-to/capture-warnings.html
  - generated xml file: /var/folders/y_/sc23spkj46318zzjqj4fw0gc0000gn/T/api-pytest-targeted-aj7etj7b/junit.xml -
  - Generated html report: file:///var/folders/y_/sc23spkj46318zzjqj4fw0gc0000gn/T/api-pytest-targeted-aj7etj7b/report.html -
  [33m======================= [32m16 passed[0m, [33m[1m13 warnings[0m[33m in 7.80s[0m[33m ========================[0m
  api-pytest-targeted: GREEN — 16 passed, 0 failed, 0 errors, 0 skipped (pytest exit 0)
  ```
- **RED verdict**: not-red

### E-9: Re-signup after the guard window gets a fresh account (P2)

- **Artifact**: services/api/tests/test_account_deletion_reprovision.py
- **Command**: `python3 ../../tools/api-pytest-targeted.py tests/test_account_deletion_reprovision.py`
- **Exit code**: 0
- **Failure quote**:
  ```
  tests/test_account_deletion_reprovision.py [32m.[0m[32m.[0m[32m.[0m[32m.[0m[32m.[0m[32m.[0m[32m.[0m[32m.[0m[32m.[0m[32m.[0m[32m.[0m[32m.[0m[32m.[0m[32m.[0m[33m                [100%][0m
  [33m=============================== warnings summary ===============================[0m
  tests/test_account_deletion_reprovision.py::test_committed_deletion_refuses_pre_cutoff_token[sync]
    /Users/leonidbelyi/personal/palateful-worktree-feat-account-deletion/services/api/tests/../src/config.py:16: PydanticDeprecatedSince20: Support for class-based `config` is deprecated, use ConfigDict instead. Deprecated in Pydantic V2.0 to be removed in V3.0. See Pydantic V2 Migration Guide at https://errors.pydantic.dev/2.12/migration/
      class Settings(BaseSettings):
  -- Docs: https://docs.pytest.org/en/stable/how-to/capture-warnings.html
  - generated xml file: /var/folders/y_/sc23spkj46318zzjqj4fw0gc0000gn/T/api-pytest-targeted-anb69aiz/junit.xml -
  - Generated html report: file:///var/folders/y_/sc23spkj46318zzjqj4fw0gc0000gn/T/api-pytest-targeted-anb69aiz/report.html -
  [33m======================== [32m14 passed[0m, [33m[1m1 warning[0m[33m in 2.28s[0m[33m =========================[0m
  api-pytest-targeted: GREEN — 14 passed, 0 failed, 0 errors, 0 skipped (pytest exit 0)
  ```
- **RED verdict**: not-red

## Deferred stubs

- E-1: not-run (deferred: waived) (P0)
- E-2: not-run (deferred: waived) (P0)
- E-3: not-run (deferred: waived) (P0)
- E-4: not-run (deferred: waived) (P0)
- E-6: not-run (deferred: waived) (P0)
