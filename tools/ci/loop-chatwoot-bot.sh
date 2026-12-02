#!/bin/bash
# Track I — chatwoot-bot (Sonnet 4.6)
# Net-new Python bot service against Chatwoot agent-bot webhook contract
# Repo: NorthstarOps/chatwoot-bot (separate from chatwoot fork)
# Risk: MEDIUM | Budget: $60 | Max runs: 15
# Reference: existing freshchat-bot is READ-ONLY — mine domain logic, don't copy code

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"

continuous-claude \
  --prompt "$(cat "$SCRIPT_DIR/specs/chatwoot-bot.md")" \
  --max-runs 15 \
  --max-cost 60 \
  --worktree \
  --merge-strategy squash \
  --notes-file SHARED_TASK_NOTES_BOT.md \
  --model claude-sonnet-4-6 \
  --owner NorthstarOps \
  --repo chatwoot-bot \
  -- --allowedTools "Read,Write,Edit,Glob,Grep,Bash"
