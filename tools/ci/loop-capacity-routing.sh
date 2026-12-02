#!/bin/bash
# Track D — Agent capacity routing overlay (Sonnet 4.6)
# Implements: CapacityAwareHandler, inbox strategy config, Vue settings
# Branch: feature/capacity-routing → community-overlay
# Risk: LOW | Budget: $30 | Max runs: 8

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"

continuous-claude \
  --prompt "$(cat "$SCRIPT_DIR/specs/capacity-routing.md")" \
  --max-runs 8 \
  --max-cost 30 \
  --worktree \
  --merge-strategy squash \
  --notes-file SHARED_TASK_NOTES_CAPACITY.md \
  --model claude-sonnet-4-6 \
  --owner NorthstarOps \
  --repo chatwoot \
  -- --allowedTools "Read,Write,Edit,Glob,Grep,Bash"
