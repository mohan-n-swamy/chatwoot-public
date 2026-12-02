# Tasks: R0 Foundation

**Spec**: ./spec.md · **Plan**: ./plan.md
Status legend: [ ] todo · [~] in-progress · [x] done (with V-gate evidence noted)

## Wave 1 (parallel)

- [x] T-001 Rulings lock (sonnet) — FROZEN banner atop `overlay/OVERLAY.md`; overlay-freeze grep job in ops CI (FR-003). Evidence: SC-003 seeded red in T-010.
- [x] T-002 Fork CI (opus) — `.github/workflows/ci.yml` in `mohan-n-swamy/chatwoot-public`: rspec (pg+redis services) incl. retrofit-policy + escalation suites, GHCR image build+push w/ digest (FR-001). Evidence: green run URL + digest = SC-001.
- [x] T-003 Ops CI (sonnet) — `.github/workflows/ci.yml` here: bot pytest, bot docker build, import smoke (FR-002). Evidence: green run = SC-002.
- [x] T-004 Bot fixes (sonnet) — Dockerfile `data/` fix, compose network name, `sentry_sdk.init()` at boot + test, StatsD metric stubs or R2 ticket w/ rationale (FR-004). Evidence: local docker build OK = SC-004, SC-011.
- [x] T-006 FP-4 doc fix-pack (sonnet) — PLAN-INDEX statuses + 17-conflict resolved-by table (auditor `audit_log_read` = APPROVED 2026-06-11); 4 ADR corrections; MEMORY D-003 amend; STATUS.md rewrite (FR-007). Evidence: SC-007/008.
- [x] T-007 B-1 exporter (sonnet) — `export_supervisor_rules.py` (automation type 2) + triage CSV + pytest fixtures + keyless `--dry-run` (FR-008). Evidence: SC-009.
- [x] T-008 B-6 forcing mechanism (haiku) — dated schedule + automated reminder bound to decommission gate (FR-009). Evidence: SC-010.

## Wave 2 (serialized, prod-touching)

- [x] T-005 VPS plumbing (main loop) — deploy key gen on VPS → add read-only to fork repo (org_bot) → `git fetch` proof (SC-005); AR_ENC keys → durable secret location; pg_dump schedule; restore test w/ row counts (SC-006, FR-005/006).

## Wave 3 (gates)

- [x] T-009 Codex independent review of all R0 diffs (FR-010). Evidence: SC-012 triage table.
- [x] T-010 V-gate evidence run — SC-001..SC-012 checklist w/ tool evidence; seeded red for overlay-freeze; commit + push to BOTH remotes (origin=org_bot, mns=mohan-n-swamy).

## User-gated (not blocking R0 close)

- B-1 live run (needs Freshdesk API key in `.env` — Mohan)
- DPDP/LLM posture + conscious-drop sign-off (R2/R3 gates)
