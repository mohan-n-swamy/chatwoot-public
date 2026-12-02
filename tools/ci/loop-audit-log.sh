#!/bin/bash
# Track A — Audit log overlay (Sonnet 4.6)
# Implements: audited gem integration, audit log viewer, tests
# Branch: feature/audit-log → community-overlay
# Risk: LOW | Budget: $40 | Max runs: 8

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"

continuous-claude \
  --prompt "$(cat "$SCRIPT_DIR/specs/audit-log.md")" \
  --max-runs 8 \
  --max-cost 40 \
  --worktree \
  --merge-strategy squash \
  --notes-file SHARED_TASK_NOTES_AUDIT.md \
  --model claude-sonnet-4-6 \
  --owner NorthstarOps \
  --repo chatwoot \
  -- --allowedTools "Read,Write,Edit,Glob,Grep,Bash"
