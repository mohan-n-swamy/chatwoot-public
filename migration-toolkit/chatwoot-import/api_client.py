"""Chatwoot API client with retry-on-429 and rate limiting.

Usage:
    from api_client import client
    resp = client.post("/contacts", json={"name": "Test"})
    resp = client.get("/contacts/search", params={"q": "+919876543210"})
"""

from __future__ import annotations

import time
from typing import Any

import requests
from requests.adapters import HTTPAdapter
from urllib3.util.retry import Retry

from config import API_BASE, CHATWOOT_API_TOKEN


class ChatwootClient:
    """HTTP client for Chatwoot API with automatic retries and rate limiting."""

    def __init__(
        self,
        base_url: str = API_BASE,
        token: str = CHATWOOT_API_TOKEN,
        max_retries: int = 5,
        requests_per_second: float = 5.0,
    ) -> None:
        self.base_url = base_url
        self.token = token
        self._min_interval = 1.0 / requests_per_second
        self._last_request_time: float = 0.0

        self.session = requests.Session()
        self.session.headers.update(
            {
                "api_access_token": self.token,
                "Content-Type": "application/json",
            }
        )

        # Retry strategy: retry on 429 (rate limit), 500, 502, 503, 504
        retry = Retry(
            total=max_retries,
            backoff_factor=1.0,
            status_forcelist=[429, 500, 502, 503, 504],
            allowed_methods=["GET", "POST", "PUT", "PATCH", "DELETE"],
            respect_retry_after_header=True,
        )
        adapter = HTTPAdapter(max_retries=retry)
        self.session.mount("http://", adapter)
        self.session.mount("https://", adapter)

    def _throttle(self) -> None:
        """Enforce rate limit by sleeping if needed."""
        now = time.time()
        elapsed = now - self._last_request_time
        if elapsed < self._min_interval:
            time.sleep(self._min_interval - elapsed)
        self._last_request_time = time.time()

    def _url(self, path: str) -> str:
        """Build full URL from relative path."""
        if path.startswith("http"):
            return path
        return f"{self.base_url}{path}"

    def get(self, path: str, **kwargs: Any) -> requests.Response:
        """GET request with throttling and retries."""
        self._throttle()
        resp = self.session.get(self._url(path), **kwargs)
        return resp

    def post(self, path: str, **kwargs: Any) -> requests.Response:
        """POST request with throttling and retries."""
        self._throttle()
        resp = self.session.post(self._url(path), **kwargs)
        return resp

    def put(self, path: str, **kwargs: Any) -> requests.Response:
        """PUT request with throttling and retries."""
        self._throttle()
        resp = self.session.put(self._url(path), **kwargs)
        return resp

    def delete(self, path: str, **kwargs: Any) -> requests.Response:
        """DELETE request with throttling and retries."""
        self._throttle()
        resp = self.session.delete(self._url(path), **kwargs)
        return resp

    def post_multipart(self, path: str, **kwargs: Any) -> requests.Response:
        """POST multipart/form-data (for file uploads like CSV import).

        Removes Content-Type header so requests sets the multipart boundary.
        Per-request header overrides MERGE with session headers, so the
        session's "Content-Type: application/json" must be popped from the
        session itself (and restored after) — otherwise it leaks into the
        multipart request and the boundary is never set.
        """
        self._throttle()
        saved_content_type = self.session.headers.pop("Content-Type", None)
        try:
            resp = self.session.post(self._url(path), **kwargs)
        finally:
            if saved_content_type is not None:
                self.session.headers["Content-Type"] = saved_content_type
        return resp


# Module-level singleton
client = ChatwootClient()
