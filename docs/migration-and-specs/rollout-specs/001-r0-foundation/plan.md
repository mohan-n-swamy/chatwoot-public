# Plan: R0 Foundation — chatwoot revival baseline

**Spec**: ./spec.md
**Status**: active

> HOW — execution mechanics, agent fleet, model routing.

## Technical Context
- Language/version: Ruby 3.4.4 / Rails 7.1.5.2 (fork), Python 3.11+ (bot/tools), GitHub Actions YAML, bash
- Dependencies: gh CLI (org_bot token for fork pushes — `TOKEN=$(gh auth token -u org_bot)` + token-URL clone/push), ssh `selfhost` (VPS), Codex CLI 0.139.0, GHCR
- Storage: GHCR `ghcr.io/org_bot/chatwoot-public`, VPS `/opt/chatwoot-fork`, secrets → VPS-external location (decided in T-005)
- Testing framework: rspec (fork), pytest (bot/tools), seeded-red proofs for G-guards
- Target platform: GitHub Actions CI + Vultr VPS (staging)
- Constraints: never build images on serving host; clean-room (no enterprise/ code); [COST: fork rspec in Actions ≈ 30-60 min/run on private-repo minutes]

## Approach

Agent fleet (parallel where independent; orchestrator = main loop):

| Task | Agent | Model | Why |
|---|---|---|---|
| T-001 rulings lock + overlay-freeze CI | sonnet | mechanical edits + simple workflow |
| T-002 fork CI workflow (FR-001, SC-001) | opus | Chatwoot CI is fiddly (pg/redis services, asset build, retrofit suites) |
| T-003 ops CI (FR-002, SC-002) | sonnet | standard pytest+docker matrix |
| T-004 bot Dockerfile/data + compose + sentry/StatsD (FR-004, SC-004/011) | sonnet | bounded code fixes |
| T-005 VPS deploy key + AR_ENC + pg_dump + restore (FR-005/006) | opus (main or agent w/ Bash over ssh) | prod-touching, careful |
| T-006 FP-4 doc fix-pack (FR-007, SC-007/008) | sonnet | judgment over 17 conflicts, text-heavy |
| T-007 B-1 exporter (FR-008, SC-009) | sonnet | small Python + tests |
| T-008 B-6 forcing mechanism (FR-009, SC-010) | haiku | small launchd/calendar plumbing |
| T-009 Codex review (FR-010, SC-012) | codex exec | independent non-Claude eyes |
| T-010 V-gate evidence run + seeded red (SC-003) + commit/push | main loop | orchestrator owns evidence |

Sequencing: T-001..T-004 + T-006..T-008 parallel → T-005 (prod, serialized) → T-009 review → T-010 gates.

Fork work: fresh disposable clone via token-URL (prior clone gone). CI must be pushed by org_bot (workflow scope check; fall back to gh api contents endpoint if push rejected).

Decisions folded in: auditor `audit_log_read` APPROVED (Mohan, 2026-06-11) → F1 amendment in T-006. DPDP/LLM posture + conscious-drop = still the maintainer's; not R0-gating (FP-1 is R2).

## Source Structure
- `.github/workflows/ci.yml` (ops repo — new: pytest + docker build + import smoke + overlay-freeze grep)
- fork: `.github/workflows/ci.yml` (new: rspec + policy gates + GHCR build/push)
- `tools/chatwoot-bot/Dockerfile`, `deploy/docker-compose.yml`, `src/main.py`/`app.py` (sentry init)
- `tools/freshworks-export/exporters/export_supervisor_rules.py` + tests
- `docs/superpowers/PLAN-INDEX.md`, `overlay/OVERLAY.md`, `MEMORY.md`, `STATUS.md`
- `~/Library/LaunchAgents/` or repo `runbooks/` (B-6 reminder)

## Complexity / risks
- Fork CI green is the long pole: Actions environment for Chatwoot (node+ruby, pg14+, redis) — may take iterations. Mitigate: copy upstream's own deleted/existing workflow patterns from `../chatwoot-upstream/.github/`.
- Private-repo Actions minutes burn (~30-60 min/run) — declare, keep pushes batched.
- T-005 touches prod VPS — serialized, confirm each destructive step.
- Codex review is advisory non-Claude redundancy; findings triaged, not auto-applied.
