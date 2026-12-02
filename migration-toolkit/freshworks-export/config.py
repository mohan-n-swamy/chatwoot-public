"""
Configuration loader for Freshworks export scripts.

Reads credentials and endpoints from environment variables (or .env file).
Validates that all required variables are set on import.
"""

import os
import sys
from pathlib import Path

from dotenv import load_dotenv

# Load .env from the same directory as this file
_env_path = Path(__file__).parent / ".env"
if _env_path.exists():
    load_dotenv(_env_path)

# --- Freshdesk ---
FRESHDESK_DOMAIN: str = os.environ.get("FRESHDESK_DOMAIN", "")
FRESHDESK_API_KEY: str = os.environ.get("FRESHDESK_API_KEY", "")
FRESHDESK_BASE_URL: str = f"https://{FRESHDESK_DOMAIN}.freshdesk.com/api/v2"

# --- Freshchat ---
FRESHCHAT_DOMAIN: str = os.environ.get("FRESHCHAT_DOMAIN", "")
FRESHCHAT_TOKEN: str = os.environ.get("FRESHCHAT_TOKEN", "")
FRESHCHAT_BASE_URL: str = f"https://{FRESHCHAT_DOMAIN}" if FRESHCHAT_DOMAIN else ""

# --- Chatwoot (for import scripts later) ---
CHATWOOT_API_URL: str = os.environ.get("CHATWOOT_API_URL", "")
CHATWOOT_API_TOKEN: str = os.environ.get("CHATWOOT_API_TOKEN", "")
CHATWOOT_ACCOUNT_ID: str = os.environ.get("CHATWOOT_ACCOUNT_ID", "")

# --- Output ---
OUTPUT_DIR: Path = Path(__file__).parent / "output"

# --- Validation ---
_REQUIRED_FRESHDESK = {
    "FRESHDESK_DOMAIN": FRESHDESK_DOMAIN,
    "FRESHDESK_API_KEY": FRESHDESK_API_KEY,
}

_REQUIRED_FRESHCHAT = {
    "FRESHCHAT_DOMAIN": FRESHCHAT_DOMAIN,
    "FRESHCHAT_TOKEN": FRESHCHAT_TOKEN,
}


def validate_freshdesk() -> None:
    """Abort if Freshdesk credentials are missing."""
    missing = [k for k, v in _REQUIRED_FRESHDESK.items() if not v]
    if missing:
        print(f"ERROR: Missing env vars: {', '.join(missing)}", file=sys.stderr)
        print("Copy .env.example to .env and fill in values.", file=sys.stderr)
        sys.exit(1)


def validate_freshchat() -> None:
    """Abort if Freshchat credentials are missing."""
    missing = [k for k, v in _REQUIRED_FRESHCHAT.items() if not v]
    if missing:
        print(f"ERROR: Missing env vars: {', '.join(missing)}", file=sys.stderr)
        print("Copy .env.example to .env and fill in values.", file=sys.stderr)
        sys.exit(1)


def ensure_output_dir() -> Path:
    """Create output directory if it doesn't exist. Returns the path."""
    OUTPUT_DIR.mkdir(parents=True, exist_ok=True)
    return OUTPUT_DIR
