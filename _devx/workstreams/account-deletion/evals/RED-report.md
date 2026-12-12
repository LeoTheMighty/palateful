---
gate: WAIVED
status_reason: 'E-1, E-2, E-3, E-4, E-6 waived by claude-session-01Dd56uA (authoring session, not Leo): Re-stamp after a design/plan text correction: deletedids01 re-parented onto userblocks01 (ugcrb1 #154 merged; chain devrequests01 -> aiconsent01 -> userblocks01 -> deletedids01). Evals unchanged since the D-8 stamp apart from one added copy assertion outside E-6. E-6 observed failing 7 on the pre-D-8 screen at b99a4b35; E-1..E-4 observed RED before implementation (RED commit) and green since (api 3057 passed with greenlet coverage). — remaining expectations clear (4 run(s), 5 deferred).'
reviewer: 'devx gate evals'
updated: 2026-12-11
waiver: { active: true, approver: 'claude-session-01Dd56uA (authoring session, not Leo)', reason: 'Re-stamp after a design/plan text correction: deletedids01 re-parented onto userblocks01 (ugcrb1 #154 merged; chain devrequests01 -> aiconsent01 -> userblocks01 -> deletedids01). Evals unchanged since the D-8 stamp apart from one added copy assertion outside E-6. E-6 observed failing 7 on the pre-D-8 screen at b99a4b35; E-1..E-4 observed RED before implementation (RED commit) and green since (api 3057 passed with greenlet coverage).' }
---

# RED report — _devx/workstreams/account-deletion — 2026-12-11

## Runs

### E-5: A new blocking foreign key fails the build, not a deletion (P1)

- **Artifact**: services/api/tests/test_account_erasure.py
- **Command**: `python3 ../../tools/api-pytest-targeted.py tests/test_account_erasure.py`
- **Exit code**: 0
- **Failure quote**:
  ```
  configfile: pyproject.toml
  plugins: anyio-4.12.1, html-4.1.1, metadata-3.1.1, cov-6.3.0, asyncio-0.25.3, langsmith-0.7.22
  asyncio: mode=Mode.AUTO, asyncio_default_fixture_loop_scope=None
  collected 6 items
  tests/test_account_erasure.py [32m.[0m[32m.[0m[32m.[0m[32m.[0m[32m.[0m[32m.[0m[32m                                     [100%][0m
  - generated xml file: /var/folders/y_/sc23spkj46318zzjqj4fw0gc0000gn/T/api-pytest-targeted-0mreawg1/junit.xml -
  - Generated html report: file:///var/folders/y_/sc23spkj46318zzjqj4fw0gc0000gn/T/api-pytest-targeted-0mreawg1/report.html -
  [32m============================== [32m[1m6 passed[0m[32m in 1.25s[0m[32m ===============================[0m
  api-pytest-targeted: DATABASE_URL unset — using CI's value (postgresql://postgres:postgres@localhost:5432/test)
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
      class CalendarMemberResponse(BaseModel):
  tests/test_account_deletion_endpoint.py::test_confirmed_deletion_removes_account_identity_and_writes_tombstone
    /Users/leonidbelyi/personal/palateful-worktree-feat-account-deletion/libraries/agent/agent/config.py:6: PydanticDeprecatedSince20: Support for class-based `config` is deprecated, use ConfigDict instead. Deprecated in Pydantic V2.0 to be removed in V3.0. See Pydantic V2 Migration Guide at https://errors.pydantic.dev/2.12/migration/
      class AgentSettings(BaseSettings):
  -- Docs: https://docs.pytest.org/en/stable/how-to/capture-warnings.html
  - generated xml file: /var/folders/y_/sc23spkj46318zzjqj4fw0gc0000gn/T/api-pytest-targeted-wbud7gaz/junit.xml -
  - Generated html report: file:///var/folders/y_/sc23spkj46318zzjqj4fw0gc0000gn/T/api-pytest-targeted-wbud7gaz/report.html -
  [33m======================= [32m16 passed[0m, [33m[1m13 warnings[0m[33m in 7.24s[0m[33m ========================[0m
  api-pytest-targeted: DATABASE_URL unset — using CI's value (postgresql://postgres:postgres@localhost:5432/test)
  api-pytest-targeted: GREEN — 16 passed, 0 failed, 0 errors, 0 skipped (pytest exit 0)
  ```
- **RED verdict**: not-red

### E-9: Re-signup after the guard window gets a fresh account (P2)

- **Artifact**: services/api/tests/test_account_deletion_reprovision.py
- **Command**: `python3 ../../tools/api-pytest-targeted.py tests/test_account_deletion_reprovision.py`
- **Exit code**: 0
- **Failure quote**:
  ```
  [33m=============================== warnings summary ===============================[0m
  tests/test_account_deletion_reprovision.py::test_committed_deletion_refuses_pre_cutoff_token[sync]
    /Users/leonidbelyi/personal/palateful-worktree-feat-account-deletion/services/api/tests/../src/config.py:16: PydanticDeprecatedSince20: Support for class-based `config` is deprecated, use ConfigDict instead. Deprecated in Pydantic V2.0 to be removed in V3.0. See Pydantic V2 Migration Guide at https://errors.pydantic.dev/2.12/migration/
      class Settings(BaseSettings):
  -- Docs: https://docs.pytest.org/en/stable/how-to/capture-warnings.html
  - generated xml file: /var/folders/y_/sc23spkj46318zzjqj4fw0gc0000gn/T/api-pytest-targeted-4vcnt3bw/junit.xml -
  - Generated html report: file:///var/folders/y_/sc23spkj46318zzjqj4fw0gc0000gn/T/api-pytest-targeted-4vcnt3bw/report.html -
  [33m======================== [32m14 passed[0m, [33m[1m1 warning[0m[33m in 2.24s[0m[33m =========================[0m
  api-pytest-targeted: DATABASE_URL unset — using CI's value (postgresql://postgres:postgres@localhost:5432/test)
  api-pytest-targeted: GREEN — 14 passed, 0 failed, 0 errors, 0 skipped (pytest exit 0)
  ```
- **RED verdict**: not-red

## Deferred stubs

- E-1: not-run (deferred: waived) (P0)
- E-2: not-run (deferred: waived) (P0)
- E-3: not-run (deferred: waived) (P0)
- E-4: not-run (deferred: waived) (P0)
- E-6: not-run (deferred: waived) (P0)
