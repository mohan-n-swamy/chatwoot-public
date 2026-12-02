#!/bin/bash
# Orchestrator loop — Opus 4.6 conductor that reviews all track state
# and produces ORCHESTRATOR_REPORT.md
#
# Usage:
#   ./tools/ci/loop-orchestrator.sh          # run once
#   watch -n 1800 ./tools/ci/loop-orchestrator.sh  # every 30 min
#
# Reads: ALL SHARED_TASK_NOTES_*.md, open PRs, CI status, STATUS.md
# Writes: ORCHESTRATOR_REPORT.md (overwritten each run)
# Does NOT: merge PRs, modify code, change specs

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"

continuous-claude \
  --prompt "$(cat "$SCRIPT_DIR/specs/orchestrator.md")" \
  --max-runs 1 \
  --max-cost 25 \
  --model claude-opus-4-6 \
  --owner NorthstarOps \
  --repo chatwoot-migration-ops \
  -- --allowedTools "Read,Glob,Grep,Bash,Write"
