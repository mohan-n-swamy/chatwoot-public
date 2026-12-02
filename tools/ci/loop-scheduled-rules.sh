#!/bin/bash
# Track F — Time-based automation sidecar (Sonnet 4.6)
# CONDITIONAL: only run if Week 0 Supervisor audit shows >30 load-bearing rules
# Implements: ScheduledRule model, EvaluateJob, condition/action builder UI
# Branch: feature/scheduled-rules-sidecar → community-overlay
# Risk: MEDIUM | Budget: $40 | Max runs: 10

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"

continuous-claude \
  --prompt "$(cat "$SCRIPT_DIR/specs/scheduled-rules.md")" \
  --max-runs 10 \
  --max-cost 40 \
  --worktree \
  --merge-strategy squash \
  --notes-file SHARED_TASK_NOTES_SCHED.md \
  --model claude-sonnet-4-6 \
  --owner NorthstarOps \
  --repo chatwoot \
  -- --allowedTools "Read,Write,Edit,Glob,Grep,Bash"
