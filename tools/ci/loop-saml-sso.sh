#!/bin/bash
# Track E — SAML SSO overlay (Sonnet 4.6)
# Implements: omniauth-saml + Devise SAML + SamlSetting model + Vue settings
# Branch: feature/saml-sso → community-overlay
# Risk: MEDIUM | Budget: $30 | Max runs: 8
# NOTE: Real IdP round-trip test must be done by Mohan manually

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"

continuous-claude \
  --prompt "$(cat "$SCRIPT_DIR/specs/saml-sso.md")" \
  --max-runs 8 \
  --max-cost 30 \
  --worktree \
  --merge-strategy squash \
  --notes-file SHARED_TASK_NOTES_SAML.md \
  --model claude-sonnet-4-6 \
  --owner NorthstarOps \
  --repo chatwoot \
  -- --allowedTools "Read,Write,Edit,Glob,Grep,Bash"
