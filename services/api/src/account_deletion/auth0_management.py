"""Delete an Auth0 identity through the Management API (FR-2, FR-7).

The repo's only other Auth0 code verifies JWTs against JWKS
(`utils/services/auth0.py`); it holds no credential that can change a user.
This client uses a machine-to-machine application's client-credentials grant
(scope `delete:users`), which Leo creates — see `MANUAL.md`. Until both
credentials are configured `get_auth0_management_client()` returns `None`
and account deletion is off (503), never half-on: deleting rows while the
identity can still sign in is the self-undoing deletion `delete_user.py`
documents.

A 404 from Auth0 counts as deleted (a retry after a commit that failed, or an
identity removed in the dashboard). Errors never carry the client secret.
"""

from __future__ import annotations

import time
from urllib.parse import quote

import httpx

#: Re-fetch the M2M token this long before Auth0 says it expires.
_TOKEN_SKEW_S = 60


class Auth0ManagementError(Exception):
    """The identity could not be deleted. The message is safe to log."""


class Auth0ManagementClient:
    def __init__(
        self,
        domain: str,
        client_id: str,
        client_secret: str,
        *,
        timeout: float = 10.0,
        transport: httpx.AsyncBaseTransport | None = None,
    ):
        self.domain = domain.removeprefix("https://").rstrip("/")
        self._client_id = client_id
        self._client_secret = client_secret
        self._timeout = timeout
        self._transport = transport
        self._token: str | None = None
        self._token_valid_until = 0.0

    async def _token_for(self, client: httpx.AsyncClient) -> str:
        if self._token and time.monotonic() < self._token_valid_until:
            return self._token
        try:
            resp = await client.post(
                f"https://{self.domain}/oauth/token",
                json={
                    "grant_type": "client_credentials",
                    "client_id": self._client_id,
                    "client_secret": self._client_secret,
                    "audience": f"https://{self.domain}/api/v2/",
                },
            )
        except httpx.HTTPError as exc:
            raise Auth0ManagementError(f"token request failed: {type(exc).__name__}") from None
        if resp.status_code != 200:
            raise Auth0ManagementError(f"token request returned HTTP {resp.status_code}")
        body = resp.json()
        self._token = body["access_token"]
        self._token_valid_until = time.monotonic() + int(body.get("expires_in", 0)) - _TOKEN_SKEW_S
        return self._token

    async def delete_user(self, auth0_id: str) -> None:
        """Delete the identity. Returns on 204 or 404; raises otherwise."""
        async with httpx.AsyncClient(timeout=self._timeout, transport=self._transport) as client:
            token = await self._token_for(client)
            try:
                resp = await client.delete(
                    f"https://{self.domain}/api/v2/users/{quote(auth0_id, safe='')}",
                    headers={"Authorization": f"Bearer {token}"},
                )
            except httpx.HTTPError as exc:
                raise Auth0ManagementError(f"delete request failed: {type(exc).__name__}") from None
        if resp.status_code in (204, 404):
            return
        self._token = None  # a 401/403 may mean a revoked or under-scoped token
        raise Auth0ManagementError(f"delete returned HTTP {resp.status_code}")


_clients: dict[tuple[str, str, str], Auth0ManagementClient] = {}


def get_auth0_management_client() -> Auth0ManagementClient | None:
    """The configured client, or `None` when deletion is not provisioned.
    Cached per credential set so the M2M token is reused across requests."""
    from config import settings

    if not (settings.auth0_mgmt_client_id and settings.auth0_mgmt_client_secret):
        return None
    key = (
        settings.auth0_mgmt_domain or settings.auth0_domain,
        settings.auth0_mgmt_client_id,
        settings.auth0_mgmt_client_secret,
    )
    if key not in _clients:
        _clients[key] = Auth0ManagementClient(*key)
    return _clients[key]
