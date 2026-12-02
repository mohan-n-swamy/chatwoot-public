"""
Shared rate limiter with exponential backoff for Freshworks APIs.

Freshdesk: 80 requests/minute
Freshchat: 30 requests/minute

Usage:
    from rate_limiter import freshdesk_get, freshchat_get

    response = freshdesk_get("/contacts", params={"page": 1})
    response = freshchat_get("/v2/users", params={"page": 1})
"""

import sys
import time
from typing import Any

import requests

from config import (
    FRESHCHAT_BASE_URL,
    FRESHCHAT_TOKEN,
    FRESHDESK_API_KEY,
    FRESHDESK_BASE_URL,
)

# --- Rate limit configuration ---
# Interval = 60s / max_requests (with a small buffer)
FRESHDESK_INTERVAL: float = 60.0 / 75  # ~0.8s between requests (5 req buffer)
FRESHCHAT_INTERVAL: float = 60.0 / 25  # ~2.4s between requests (5 req buffer)

MAX_RETRIES: int = 5
INITIAL_BACKOFF: float = 5.0  # seconds

# Track last request time per API
_last_freshdesk_request: float = 0.0
_last_freshchat_request: float = 0.0


def _wait_for_rate_limit(last_time: float, interval: float) -> float:
    """Sleep if needed to respect rate limit. Returns current time after wait."""
    now = time.time()
    elapsed = now - last_time
    if elapsed < interval:
        time.sleep(interval - elapsed)
    return time.time()


def _request_with_retry(
    method: str,
    url: str,
    *,
    auth: tuple[str, str] | None = None,
    headers: dict[str, str] | None = None,
    params: dict[str, Any] | None = None,
    last_time: float,
    interval: float,
    api_name: str,
) -> tuple[requests.Response, float]:
    """
    Make an HTTP request with rate limiting and exponential backoff on 429/5xx.

    Returns (response, updated_last_time).
    Raises requests.HTTPError after MAX_RETRIES exhausted.
    """
    backoff = INITIAL_BACKOFF

    for attempt in range(1, MAX_RETRIES + 1):
        last_time = _wait_for_rate_limit(last_time, interval)

        try:
            resp = requests.request(
                method,
                url,
                auth=auth,
                headers=headers,
                params=params,
                timeout=30,
            )
        except requests.ConnectionError as e:
            print(
                f"  [{api_name}] Connection error (attempt {attempt}/{MAX_RETRIES}): {e}",
                file=sys.stderr,
            )
            if attempt == MAX_RETRIES:
                raise
            time.sleep(backoff)
            backoff *= 2
            continue

        if resp.status_code == 429:
            # Rate limited. Check Retry-After header or use backoff.
            retry_after = resp.headers.get("Retry-After")
            wait = float(retry_after) if retry_after else backoff
            print(
                f"  [{api_name}] Rate limited (429). Waiting {wait:.1f}s "
                f"(attempt {attempt}/{MAX_RETRIES})",
                file=sys.stderr,
            )
            time.sleep(wait)
            backoff *= 2
            continue

        if resp.status_code >= 500:
            print(
                f"  [{api_name}] Server error {resp.status_code} "
                f"(attempt {attempt}/{MAX_RETRIES}). Waiting {backoff:.1f}s",
                file=sys.stderr,
            )
            if attempt == MAX_RETRIES:
                resp.raise_for_status()
            time.sleep(backoff)
            backoff *= 2
            continue

        # Success or client error (4xx other than 429) -- return immediately
        resp.raise_for_status()
        return resp, last_time

    # Should not reach here, but just in case
    raise RuntimeError(f"[{api_name}] Exhausted {MAX_RETRIES} retries for {url}")


def freshdesk_get(endpoint: str, params: dict[str, Any] | None = None) -> requests.Response:
    """
    GET request to Freshdesk API with rate limiting and retry.

    Args:
        endpoint: API path, e.g. "/contacts" (without base URL).
        params: Query parameters.

    Returns:
        requests.Response with JSON data.
    """
    global _last_freshdesk_request
    url = f"{FRESHDESK_BASE_URL}{endpoint}"
    resp, _last_freshdesk_request = _request_with_retry(
        "GET",
        url,
        auth=(FRESHDESK_API_KEY, "X"),
        params=params,
        last_time=_last_freshdesk_request,
        interval=FRESHDESK_INTERVAL,
        api_name="Freshdesk",
    )
    return resp


def freshchat_get(endpoint: str, params: dict[str, Any] | None = None) -> requests.Response:
    """
    GET request to Freshchat API with rate limiting and retry.

    Args:
        endpoint: API path, e.g. "/v2/users" (without base URL).
        params: Query parameters.

    Returns:
        requests.Response with JSON data.
    """
    global _last_freshchat_request
    url = f"{FRESHCHAT_BASE_URL}{endpoint}"
    resp, _last_freshchat_request = _request_with_retry(
        "GET",
        url,
        headers={
            "Authorization": f"Bearer {FRESHCHAT_TOKEN}",
            "Content-Type": "application/json",
        },
        params=params,
        last_time=_last_freshchat_request,
        interval=FRESHCHAT_INTERVAL,
        api_name="Freshchat",
    )
    return resp
