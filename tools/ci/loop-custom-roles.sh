#!/bin/bash
# Track B — Custom roles overlay (Sonnet 4.6)
# Implements: rolify + Pundit policy retrofit + Vue admin
# Branch: feature/custom-roles → community-overlay
# Risk: HIGH (privilege escalation surface) | Budget: $60 | Max runs: 15
# SECURITY: Mohan MUST read every modified app/policies/*.rb before merge

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"

continuous-claude \
  --prompt "$(cat "$SCRIPT_DIR/specs/custom-roles.md")" \
  --max-runs 15 \
  --max-cost 60 \
  --worktree \
  --merge-strategy squash \
  --notes-file SHARED_TASK_NOTES_ROLES.md \
  --model claude-sonnet-4-6 \
  --owner NorthstarOps \
  --repo chatwoot \
  --review-prompt "CRITICAL: This PR touches Pundit policies. Review EVERY policy change for privilege escalation. Check that every role is explicitly denied actions it should not have. Flag any implicit allows. List every modified policy file." \
  -- --allowedTools "Read,Write,Edit,Glob,Grep,Bash"
