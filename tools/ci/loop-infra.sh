#!/bin/bash
# Track G — Infrastructure (Sonnet 4.6)
# Phase 1: selfhost Docker Compose for Chatwoot dev
# Phase 2: AWS Terraform for production (Week 6-7)
# Repo: chatwoot-migration-ops (not chatwoot fork)
# Risk: MEDIUM | Budget: $40 | Max runs: 10

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"

continuous-claude \
  --prompt "$(cat "$SCRIPT_DIR/specs/infra.md")" \
  --max-runs 10 \
  --max-cost 40 \
  --worktree \
  --merge-strategy squash \
  --notes-file SHARED_TASK_NOTES_INFRA.md \
  --model claude-sonnet-4-6 \
  --owner NorthstarOps \
  --repo chatwoot-migration-ops \
  -- --allowedTools "Read,Write,Edit,Glob,Grep,Bash"
