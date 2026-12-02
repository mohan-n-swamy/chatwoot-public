#!/usr/bin/env bash
# Creates a clean-room upstream Chatwoot CE fork with enterprise/ stripped and ready for portable-overlay/
set -euo pipefail
TARGET_REPO="${TARGET_REPO:?Set TARGET_REPO=https://github.com/your-org/chatwoot-public.git}"
UPSTREAM_REF="${UPSTREAM_REF:-v4.14.2}"
CLONE_DIR="$(mktemp -d)"
trap 'rm -rf "$CLONE_DIR"' EXIT
git clone --single-branch --branch "$UPSTREAM_REF" https://github.com/chatwoot/chatwoot.git "$CLONE_DIR"
cd "$CLONE_DIR"
rm -rf enterprise/ spec/enterprise/ .github/workflows/
git checkout -b community-overlay
git add -A
git commit -m "chore: strip enterprise/ directory for 100% MIT clean-room overlay"
git remote set-url origin "$TARGET_REPO"
echo "Clean-room fork prepared on community-overlay for $TARGET_REPO"
