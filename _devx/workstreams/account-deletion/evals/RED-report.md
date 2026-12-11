---
gate: PASS
status_reason: 'Every runnable expectation observed RED for the right reason (9 run(s), 0 deferred).'
reviewer: 'devx gate evals'
updated: 2026-12-11
waiver: { active: false, approver: null, reason: null }
---

# RED report — _devx/workstreams/account-deletion — 2026-12-11

## Runs

### E-1: A still-valid token never recreates a deleted user (P0)

- **Artifact**: services/api/tests/test_account_deletion_reprovision.py
- **Command**: `python3 ../../tools/api-pytest-targeted.py tests/test_account_deletion_reprovision.py`
- **Exit code**: 1
- **Failure quote**:
  ```
  [31mFAILED[0m tests/test_account_deletion_reprovision.py::[1mtest_committed_deletion_refuses_pre_cutoff_token[async][0m - Failed: RED[E-1:async:recreated] a token issued before the deletion authent...
  [31mFAILED[0m tests/test_account_deletion_reprovision.py::[1mtest_committed_deletion_refuses_pre_cutoff_token[mcp][0m - Failed: RED[E-1:mcp:recreated] a token issued before the deletion authentic...
  [31mFAILED[0m tests/test_account_deletion_reprovision.py::[1mtest_deletion_committing_at_the_user_lookup_still_refuses[sync][0m - Failed: RED[E-1:sync:recreated-at-lookup] the user was re-provisioned (user...
  [31mFAILED[0m tests/test_account_deletion_reprovision.py::[1mtest_deletion_committing_at_the_user_lookup_still_refuses[async][0m - Failed: RED[E-1:async:recreated-at-lookup] a token issued before the deleti...
  [31mFAILED[0m tests/test_account_deletion_reprovision.py::[1mtest_deletion_committing_at_the_user_lookup_still_refuses[mcp][0m - Failed: RED[E-1:mcp:recreated-at-lookup] a token issued before the deletion...
  [31mFAILED[0m tests/test_account_deletion_reprovision.py::[1mtest_token_without_iat_is_refused_for_a_deleted_identity[sync][0m - Failed: RED[E-1:sync:no-iat-recreated] the user was re-provisioned (users r...
  [31mFAILED[0m tests/test_account_deletion_reprovision.py::[1mtest_token_without_iat_is_refused_for_a_deleted_identity[async][0m - Failed: RED[E-1:async:no-iat-recreated] a token issued before the deletion ...
  [31mFAILED[0m tests/test_account_deletion_reprovision.py::[1mtest_token_without_iat_is_refused_for_a_deleted_identity[mcp][0m - Failed: RED[E-1:mcp:no-iat-recreated] a token issued before the deletion au...
  [31m==================== [31m[1m9 failed[0m, [32m5 passed[0m, [33m1 warning[0m[31m in 6.32s[0m[31m ====================[0m
  api-pytest-targeted: RED — 5 passed, 9 failed, 0 errors, 0 skipped (pytest exit 1)
  ```
- **RED verdict**: right-reason

### E-2: Deletion removes the account and the identity together (P0)

- **Artifact**: services/api/tests/test_account_deletion_endpoint.py
- **Command**: `python3 ../../tools/api-pytest-targeted.py tests/test_account_deletion_endpoint.py`
- **Exit code**: 1
- **Failure quote**:
  ```
  [31mFAILED[0m tests/test_account_deletion_endpoint.py::[1mtest_record_purge_failure_writes_an_audit_row_without_identity[0m - Failed: RED[E-8:no-media-module] account_deletion.media missing: No module ...
  [31mFAILED[0m tests/test_account_deletion_endpoint.py::[1mtest_purge_skips_buckets_that_are_not_configured[0m - Failed: RED[E-8:no-media-module] account_deletion.media missing: No module ...
  [31mFAILED[0m tests/test_account_deletion_endpoint.py::[1mtest_client_gets_a_token_once_and_deletes_with_an_encoded_id[0m - Failed: RED[E-2:no-auth0-client] account_deletion.auth0_management missing:...
  [31mFAILED[0m tests/test_account_deletion_endpoint.py::[1mtest_client_treats_404_as_already_deleted[0m - Failed: RED[E-2:no-auth0-client] account_deletion.auth0_management missing:...
  [31mFAILED[0m tests/test_account_deletion_endpoint.py::[1mtest_client_raises_without_leaking_the_secret[token-401][0m - Failed: RED[E-2:no-auth0-client] account_deletion.auth0_management missing:...
  [31mFAILED[0m tests/test_account_deletion_endpoint.py::[1mtest_client_raises_without_leaking_the_secret[delete-500][0m - Failed: RED[E-2:no-auth0-client] account_deletion.auth0_management missing:...
  [31mFAILED[0m tests/test_account_deletion_endpoint.py::[1mtest_client_raises_without_leaking_the_secret[timeout][0m - Failed: RED[E-2:no-auth0-client] account_deletion.auth0_management missing:...
  [31mFAILED[0m tests/test_account_deletion_endpoint.py::[1mtest_factory_needs_both_credentials_and_prefers_the_mgmt_domain[0m - Failed: RED[E-2:no-auth0-client] account_deletion.auth0_management missing:...
  [31m======================= [31m[1m16 failed[0m, [33m13 warnings[0m[31m in 4.09s[0m[31m ========================[0m
  api-pytest-targeted: RED — 0 passed, 16 failed, 0 errors, 0 skipped (pytest exit 1)
  ```
- **RED verdict**: right-reason

### E-3: A deletion that cannot finish changes nothing (P0)

- **Artifact**: services/api/tests/test_account_deletion_endpoint.py
- **Command**: `python3 ../../tools/api-pytest-targeted.py tests/test_account_deletion_endpoint.py`
- **Exit code**: 1
- **Failure quote**:
  ```
  [31mFAILED[0m tests/test_account_deletion_endpoint.py::[1mtest_record_purge_failure_writes_an_audit_row_without_identity[0m - Failed: RED[E-8:no-media-module] account_deletion.media missing: No module ...
  [31mFAILED[0m tests/test_account_deletion_endpoint.py::[1mtest_purge_skips_buckets_that_are_not_configured[0m - Failed: RED[E-8:no-media-module] account_deletion.media missing: No module ...
  [31mFAILED[0m tests/test_account_deletion_endpoint.py::[1mtest_client_gets_a_token_once_and_deletes_with_an_encoded_id[0m - Failed: RED[E-2:no-auth0-client] account_deletion.auth0_management missing:...
  [31mFAILED[0m tests/test_account_deletion_endpoint.py::[1mtest_client_treats_404_as_already_deleted[0m - Failed: RED[E-2:no-auth0-client] account_deletion.auth0_management missing:...
  [31mFAILED[0m tests/test_account_deletion_endpoint.py::[1mtest_client_raises_without_leaking_the_secret[token-401][0m - Failed: RED[E-2:no-auth0-client] account_deletion.auth0_management missing:...
  [31mFAILED[0m tests/test_account_deletion_endpoint.py::[1mtest_client_raises_without_leaking_the_secret[delete-500][0m - Failed: RED[E-2:no-auth0-client] account_deletion.auth0_management missing:...
  [31mFAILED[0m tests/test_account_deletion_endpoint.py::[1mtest_client_raises_without_leaking_the_secret[timeout][0m - Failed: RED[E-2:no-auth0-client] account_deletion.auth0_management missing:...
  [31mFAILED[0m tests/test_account_deletion_endpoint.py::[1mtest_factory_needs_both_credentials_and_prefers_the_mgmt_domain[0m - Failed: RED[E-2:no-auth0-client] account_deletion.auth0_management missing:...
  [31m======================= [31m[1m16 failed[0m, [33m13 warnings[0m[31m in 3.41s[0m[31m ========================[0m
  api-pytest-targeted: RED — 0 passed, 16 failed, 0 errors, 0 skipped (pytest exit 1)
  ```
- **RED verdict**: right-reason

### E-4: Solo spaces go, shared spaces stay with a new owner (P0)

- **Artifact**: services/api/tests/test_account_erasure.py
- **Command**: `python3 ../../tools/api-pytest-targeted.py tests/test_account_erasure.py`
- **Exit code**: 1
- **Failure quote**:
  ```
  - Generated html report: file:///var/folders/y_/sc23spkj46318zzjqj4fw0gc0000gn/T/api-pytest-targeted-6axqjy36/report.html -
  [36m[1m=========================== short test summary info ============================[0m
  [31mFAILED[0m tests/test_account_erasure.py::[1mtest_erasure_deletes_solo_spaces_and_hands_shared_ones_over[0m - Failed: RED[E-4:no-erasure-module] account_deletion.erasure missing: No mod...
  [31mFAILED[0m tests/test_account_erasure.py::[1mtest_erasure_commits_nothing_itself[0m - Failed: RED[E-4:no-erasure-module] account_deletion.erasure missing: No mod...
  [31mFAILED[0m tests/test_account_erasure.py::[1mtest_erasure_of_a_missing_user_returns_none[0m - Failed: RED[E-4:no-erasure-module] account_deletion.erasure missing: No mod...
  [31mFAILED[0m tests/test_account_erasure.py::[1mtest_second_deletion_of_a_resigned_up_identity_refreshes_the_tombstone[0m - Failed: RED[E-4:no-erasure-module] account_deletion.erasure missing: No mod...
  [31mFAILED[0m tests/test_account_erasure.py::[1mtest_schema_has_no_unhandled_blocking_foreign_key[0m - Failed: RED[E-4:no-erasure-module] account_deletion.erasure missing: No mod...
  [31mFAILED[0m tests/test_account_erasure.py::[1mtest_schema_guard_names_an_injected_blocking_key[0m - Failed: RED[E-4:no-erasure-module] account_deletion.erasure missing: No mod...
  [31m============================== [31m[1m6 failed[0m[31m in 1.27s[0m[31m ===============================[0m
  api-pytest-targeted: RED — 0 passed, 6 failed, 0 errors, 0 skipped (pytest exit 1)
  ```
- **RED verdict**: right-reason

### E-5: A new blocking foreign key fails the build, not a deletion (P1)

- **Artifact**: services/api/tests/test_account_erasure.py
- **Command**: `python3 ../../tools/api-pytest-targeted.py tests/test_account_erasure.py`
- **Exit code**: 1
- **Failure quote**:
  ```
  - Generated html report: file:///var/folders/y_/sc23spkj46318zzjqj4fw0gc0000gn/T/api-pytest-targeted-jbdtmxtp/report.html -
  [36m[1m=========================== short test summary info ============================[0m
  [31mFAILED[0m tests/test_account_erasure.py::[1mtest_erasure_deletes_solo_spaces_and_hands_shared_ones_over[0m - Failed: RED[E-4:no-erasure-module] account_deletion.erasure missing: No mod...
  [31mFAILED[0m tests/test_account_erasure.py::[1mtest_erasure_commits_nothing_itself[0m - Failed: RED[E-4:no-erasure-module] account_deletion.erasure missing: No mod...
  [31mFAILED[0m tests/test_account_erasure.py::[1mtest_erasure_of_a_missing_user_returns_none[0m - Failed: RED[E-4:no-erasure-module] account_deletion.erasure missing: No mod...
  [31mFAILED[0m tests/test_account_erasure.py::[1mtest_second_deletion_of_a_resigned_up_identity_refreshes_the_tombstone[0m - Failed: RED[E-4:no-erasure-module] account_deletion.erasure missing: No mod...
  [31mFAILED[0m tests/test_account_erasure.py::[1mtest_schema_has_no_unhandled_blocking_foreign_key[0m - Failed: RED[E-4:no-erasure-module] account_deletion.erasure missing: No mod...
  [31mFAILED[0m tests/test_account_erasure.py::[1mtest_schema_guard_names_an_injected_blocking_key[0m - Failed: RED[E-4:no-erasure-module] account_deletion.erasure missing: No mod...
  [31m============================== [31m[1m6 failed[0m[31m in 1.22s[0m[31m ===============================[0m
  api-pytest-targeted: RED — 0 passed, 6 failed, 0 errors, 0 skipped (pytest exit 1)
  ```
- **RED verdict**: right-reason

### E-6: The in-app entry point cannot be hit by accident (P0)

- **Artifact**: app/test/features/profile/delete_account_screen_test.dart
- **Command**: `flutter test test/features/profile/delete_account_screen_test.dart`
- **Exit code**: 1
- **Failure quote**:
  ```
  ════════════════════════════════════════════════════════════════════════════════════════════════════
  ══╡ EXCEPTION CAUGHT BY FLUTTER TEST FRAMEWORK ╞════════════════════════════════════════════════════
  The following message was thrown:
  Multiple exceptions (2) were detected during the running of the current test, and at least one was
  unexpected.
  ════════════════════════════════════════════════════════════════════════════════════════════════════
  00:02 +0 -5: network failure: stays signed in, says nothing was deleted [E]
    Test failed. See exception logs above.
    The test description was: network failure: stays signed in, says nothing was deleted
  00:02 +0 -5: Some tests failed.
  ```
- **RED verdict**: right-reason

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
- **Exit code**: 1
- **Failure quote**:
  ```
  [31mFAILED[0m tests/test_account_deletion_endpoint.py::[1mtest_record_purge_failure_writes_an_audit_row_without_identity[0m - Failed: RED[E-8:no-media-module] account_deletion.media missing: No module ...
  [31mFAILED[0m tests/test_account_deletion_endpoint.py::[1mtest_purge_skips_buckets_that_are_not_configured[0m - Failed: RED[E-8:no-media-module] account_deletion.media missing: No module ...
  [31mFAILED[0m tests/test_account_deletion_endpoint.py::[1mtest_client_gets_a_token_once_and_deletes_with_an_encoded_id[0m - Failed: RED[E-2:no-auth0-client] account_deletion.auth0_management missing:...
  [31mFAILED[0m tests/test_account_deletion_endpoint.py::[1mtest_client_treats_404_as_already_deleted[0m - Failed: RED[E-2:no-auth0-client] account_deletion.auth0_management missing:...
  [31mFAILED[0m tests/test_account_deletion_endpoint.py::[1mtest_client_raises_without_leaking_the_secret[token-401][0m - Failed: RED[E-2:no-auth0-client] account_deletion.auth0_management missing:...
  [31mFAILED[0m tests/test_account_deletion_endpoint.py::[1mtest_client_raises_without_leaking_the_secret[delete-500][0m - Failed: RED[E-2:no-auth0-client] account_deletion.auth0_management missing:...
  [31mFAILED[0m tests/test_account_deletion_endpoint.py::[1mtest_client_raises_without_leaking_the_secret[timeout][0m - Failed: RED[E-2:no-auth0-client] account_deletion.auth0_management missing:...
  [31mFAILED[0m tests/test_account_deletion_endpoint.py::[1mtest_factory_needs_both_credentials_and_prefers_the_mgmt_domain[0m - Failed: RED[E-2:no-auth0-client] account_deletion.auth0_management missing:...
  [31m======================= [31m[1m16 failed[0m, [33m13 warnings[0m[31m in 3.19s[0m[31m ========================[0m
  api-pytest-targeted: RED — 0 passed, 16 failed, 0 errors, 0 skipped (pytest exit 1)
  ```
- **RED verdict**: right-reason

### E-9: Re-signup after the guard window gets a fresh account (P2)

- **Artifact**: services/api/tests/test_account_deletion_reprovision.py
- **Command**: `python3 ../../tools/api-pytest-targeted.py tests/test_account_deletion_reprovision.py`
- **Exit code**: 1
- **Failure quote**:
  ```
  [31mFAILED[0m tests/test_account_deletion_reprovision.py::[1mtest_committed_deletion_refuses_pre_cutoff_token[async][0m - Failed: RED[E-1:async:recreated] a token issued before the deletion authent...
  [31mFAILED[0m tests/test_account_deletion_reprovision.py::[1mtest_committed_deletion_refuses_pre_cutoff_token[mcp][0m - Failed: RED[E-1:mcp:recreated] a token issued before the deletion authentic...
  [31mFAILED[0m tests/test_account_deletion_reprovision.py::[1mtest_deletion_committing_at_the_user_lookup_still_refuses[sync][0m - Failed: RED[E-1:sync:recreated-at-lookup] the user was re-provisioned (user...
  [31mFAILED[0m tests/test_account_deletion_reprovision.py::[1mtest_deletion_committing_at_the_user_lookup_still_refuses[async][0m - Failed: RED[E-1:async:recreated-at-lookup] a token issued before the deleti...
  [31mFAILED[0m tests/test_account_deletion_reprovision.py::[1mtest_deletion_committing_at_the_user_lookup_still_refuses[mcp][0m - Failed: RED[E-1:mcp:recreated-at-lookup] a token issued before the deletion...
  [31mFAILED[0m tests/test_account_deletion_reprovision.py::[1mtest_token_without_iat_is_refused_for_a_deleted_identity[sync][0m - Failed: RED[E-1:sync:no-iat-recreated] the user was re-provisioned (users r...
  [31mFAILED[0m tests/test_account_deletion_reprovision.py::[1mtest_token_without_iat_is_refused_for_a_deleted_identity[async][0m - Failed: RED[E-1:async:no-iat-recreated] a token issued before the deletion ...
  [31mFAILED[0m tests/test_account_deletion_reprovision.py::[1mtest_token_without_iat_is_refused_for_a_deleted_identity[mcp][0m - Failed: RED[E-1:mcp:no-iat-recreated] a token issued before the deletion au...
  [31m==================== [31m[1m9 failed[0m, [32m5 passed[0m, [33m1 warning[0m[31m in 4.13s[0m[31m ====================[0m
  api-pytest-targeted: RED — 5 passed, 9 failed, 0 errors, 0 skipped (pytest exit 1)
  ```
- **RED verdict**: right-reason

## Deferred stubs

- none
