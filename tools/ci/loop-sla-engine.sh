#!/bin/bash
# Track C — SLA engine overlay (Sonnet 4.6)
# Implements: SlaPolicy, AppliedSla, SlaEvent, EvaluateService, business hours, Vue UI
# Branch: feature/sla-engine → community-overlay
# Risk: HIGH (time-math complexity) | Budget: $80 | Max runs: 20
# CRITICAL PATH — this is the most complex feature

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"

continuous-claude \
  --prompt "$(cat "$SCRIPT_DIR/specs/sla-engine.md")" \
  --max-runs 20 \
  --max-cost 80 \
  --worktree \
  --merge-strategy squash \
  --notes-file SHARED_TASK_NOTES_SLA.md \
  --model claude-sonnet-4-6 \
  --owner NorthstarOps \
  --repo chatwoot \
  --review-prompt "Review SLA time-math logic. Check: DST handling, business-hours pause, holiday exclusion, breach idempotency, timezone-aware weekly schedule. Flag any hardcoded timezone assumptions. Verify the Friday-5pm-to-Monday-11am FRT test case." \
  -- --allowedTools "Read,Write,Edit,Glob,Grep,Bash"
