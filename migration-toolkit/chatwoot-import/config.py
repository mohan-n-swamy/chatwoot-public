"""Chatwoot API configuration.

Loads from environment variables (or .env file via python-dotenv):
  CHATWOOT_API_URL       - Base URL (e.g., https://chat.ops.example.orgternal)
  CHATWOOT_API_TOKEN     - User or bot API access token
  CHATWOOT_ACCOUNT_ID    - Numeric account ID
"""

from __future__ import annotations

import os
import sys
from pathlib import Path

from dotenv import load_dotenv

# Load .env from the same directory as this file
_ENV_PATH = Path(__file__).resolve().parent / ".env"
load_dotenv(_ENV_PATH)


def _require(key: str) -> str:
    val = os.environ.get(key, "").strip()
    if not val:
        print(f"FATAL: environment variable {key} is not set. See .env.example")
        sys.exit(1)
    return val


CHATWOOT_API_URL: str = _require("CHATWOOT_API_URL").rstrip("/")
CHATWOOT_API_TOKEN: str = _require("CHATWOOT_API_TOKEN")
CHATWOOT_ACCOUNT_ID: str = _require("CHATWOOT_ACCOUNT_ID")

# Derived base path for account-scoped API calls
API_BASE: str = f"{CHATWOOT_API_URL}/api/v1/accounts/{CHATWOOT_ACCOUNT_ID}"
