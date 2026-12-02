#!/bin/bash
# Track H — Data migration scripts (Sonnet 4.6)
# Implements: Freshworks export scripts, transform pipeline, Chatwoot import scripts
# Repo: chatwoot-migration-ops
# Risk: LOW-MEDIUM | Budget: $50 | Max runs: 12
# Claude Code's sweet spot: well-defined inputs/outputs, repetitive patterns

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"

continuous-claude \
  --prompt "$(cat "$SCRIPT_DIR/specs/data-migration.md")" \
  --max-runs 12 \
  --max-cost 50 \
  --worktree \
  --merge-strategy squash \
  --notes-file SHARED_TASK_NOTES_MIGRATION.md \
  --model claude-sonnet-4-6 \
  --owner NorthstarOps \
  --repo chatwoot-migration-ops \
  -- --allowedTools "Read,Write,Edit,Glob,Grep,Bash"
