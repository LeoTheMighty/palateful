"""pvnote1 — the privacy-policy update notice across the API (policy §9).

`GET /v1/users/me` says whether this user is due the one-time notice;
`PUT /v1/users/me/privacy-policy-notice` records that it was shown. The default
`mock_user` has been told about the current version (conftest), as every new
account is at creation; each test that needs a pre-pvnote1 account sets the
attribute to None.
"""

from __future__ import annotations

from conftest import MockExecuteResult
from utils.models.error_log import ErrorLog
from utils.models.user import PRIVACY_POLICY_VERSION

NEVER_TOLD = {"privacy_policy_version_notified": None, "privacy_policy_notified_at": None}
TOLD_OLDER = {"privacy_policy_version_notified": "1.0"}
TOLD_NEWER = {"privacy_policy_version_notified": "99.0"}
CORRUPT = {"privacy_policy_version_notified": "one point one"}


def _set(user, attrs):
    for key, value in attrs.items():
        setattr(user, key, value)


def _audit_rows(mock_async_db):
    return [
        call.args[0]
        for call in mock_async_db.db.add.call_args_list
        if isinstance(call.args[0], ErrorLog)
    ]


class TestNoticeState:
    def _me(self, client, mock_async_db):
        mock_async_db.db.execute.return_value = MockExecuteResult([0])
        return client.get("/v1/users/me").json()["privacy_policy"]

    def test_pre_pvnote1_account_is_due_a_notice(self, client, mock_user, mock_async_db):
        _set(mock_user, NEVER_TOLD)
        assert self._me(client, mock_async_db) == {
            "current_version": PRIVACY_POLICY_VERSION,
            "notified_version": None,
            "notified_at": None,
            "needs_notice": True,
        }

    def test_new_account_stamped_at_creation_is_not(self, client, mock_user, mock_async_db):
        state = self._me(client, mock_async_db)
        assert state["notified_version"] == PRIVACY_POLICY_VERSION
        assert state["notified_at"] is not None
        assert state["needs_notice"] is False

    def test_told_about_an_older_version_is_due_again(self, client, mock_user, mock_async_db):
        _set(mock_user, TOLD_OLDER)
        state = self._me(client, mock_async_db)
        assert state["notified_version"] == "1.0"
        assert state["needs_notice"] is True

    def test_told_about_a_newer_version_is_not_re_notified(self, client, mock_user, mock_async_db):
        # A rollback of the policy must not nag everyone who saw the newer one.
        _set(mock_user, TOLD_NEWER)
        assert self._me(client, mock_async_db)["needs_notice"] is False

    def test_a_corrupt_record_fails_toward_notice(self, client, mock_user, mock_async_db):
        _set(mock_user, CORRUPT)
        assert self._me(client, mock_async_db)["needs_notice"] is True


class TestAcknowledge:
    URL = "/v1/users/me/privacy-policy-notice"

    def _put(self, client, version=PRIVACY_POLICY_VERSION):
        return client.put(self.URL, json={"version": version})

    def test_records_and_audits_from_never_told(self, client, mock_user, mock_async_db):
        _set(mock_user, NEVER_TOLD)
        response = self._put(client)
        assert response.status_code == 200
        body = response.json()
        assert body["notified_version"] == PRIVACY_POLICY_VERSION
        assert body["needs_notice"] is False
        assert body["current_version"] == PRIVACY_POLICY_VERSION
        assert mock_user.privacy_policy_version_notified == PRIVACY_POLICY_VERSION
        assert mock_user.privacy_policy_notified_at is not None
        (audit,) = _audit_rows(mock_async_db)
        assert audit.service == "audit"
        assert audit.error_type == "PrivacyPolicyNotice"
        assert audit.user_id == mock_user.id
        assert f"none -> {PRIVACY_POLICY_VERSION}" in audit.error_message
        # Ids and versions only — never the email or name.
        assert mock_user.email not in audit.error_message
        mock_async_db.db.commit.assert_awaited()
        mock_async_db.db.refresh.assert_awaited()

    def test_records_the_step_from_an_older_version(self, client, mock_user, mock_async_db):
        _set(mock_user, TOLD_OLDER)
        response = self._put(client)
        assert response.status_code == 200
        assert mock_user.privacy_policy_version_notified == PRIVACY_POLICY_VERSION
        (audit,) = _audit_rows(mock_async_db)
        assert f"1.0 -> {PRIVACY_POLICY_VERSION}" in audit.error_message

    def test_repeat_for_the_recorded_version_writes_nothing(self, client, mock_user, mock_async_db):
        before = mock_user.privacy_policy_notified_at
        response = self._put(client)
        assert response.status_code == 200
        assert response.json()["needs_notice"] is False
        assert mock_user.privacy_policy_notified_at == before
        assert _audit_rows(mock_async_db) == []
        mock_async_db.db.commit.assert_not_awaited()

    def test_another_version_is_refused_and_nothing_is_written(self, client, mock_user, mock_async_db):
        _set(mock_user, NEVER_TOLD)
        response = self._put(client, version="1.0")
        assert response.status_code == 409
        body = response.json()
        assert body["error_code"] == 322
        assert body["data"]["current_version"] == PRIVACY_POLICY_VERSION
        assert body["retryable"] is False
        assert mock_user.privacy_policy_version_notified is None
        assert _audit_rows(mock_async_db) == []
        mock_async_db.db.commit.assert_not_awaited()

    def test_an_empty_version_is_a_validation_error(self, client, mock_user, mock_async_db):
        _set(mock_user, NEVER_TOLD)
        response = self._put(client, version="")
        assert response.status_code == 422
        assert mock_user.privacy_policy_version_notified is None
