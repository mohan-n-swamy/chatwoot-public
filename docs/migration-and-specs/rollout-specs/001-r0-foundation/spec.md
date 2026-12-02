# Feature: R0 Foundation — chatwoot revival baseline

**Status**: active
**Created**: 2026-06-11
**Input**: Execute R0 from `docs/superpowers/plans/12-revival-spec.md` §4: rulings locked · FP-3 deploy plumbing · FP-4 doc fixes · B-1 supervisor-rules export · B-6 scheduled · fork CI green on 4.12.1 = revival baseline proven.

> WHAT and WHY only — NO tech stack, frameworks, APIs, or code. That lives in plan.md.

## End-State

R0 complete = the project is provably revivable and drift-proof:

1. **Rulings mechanically locked.** `overlay/OVERLAY.md` opens with a FROZEN banner naming the fork as the only Rails source of truth. A CI guard in this repo fails any commit that touches `overlay/app/**`. STATUS.md rewritten to reflect revival reality (fork canonical, bot Node/TS, deployment dead → rebuilding).
2. **Deploy plumbing exists and is proven.** The fork repo has CI that runs the full spec suite (incl. the 19-policy retrofit + escalation suites) and builds a container image pushed to a registry with a pinned digest — green on the 4.12.1 baseline. This ops repo has CI that runs bot tests, builds the bot image, and smoke-tests import tooling. The bot image actually builds (broken `data/` copy and compose network name fixed). The VPS can pull the private fork (deploy key). AR_ENCRYPTION keys live in a durable secret location with a scheduled DB dump + documented restore test. Error tracking initialises at bot boot and the three agreed health metrics are emitted; the Rails job dashboard is reachable by admins.
3. **Doc corpus de-conflicted.** PLAN-INDEX shows true statuses (5 "AGENT WRITING" → COMPLETE); all 17 audit-§10 conflicts have one-line resolutions in a resolved-by table — including the now-APPROVED auditor ruling (auditor role gets audit-log read; F1 amended); 4 ADR corrections applied; MEMORY D-003 amended (rolify out); STATUS.md rewrite (item 1).
4. **B-1 shipped.** Supervisor-rules export (automation type 2) exists with a triage CSV output; unit-tested; the live run is gated only on the Freshdesk API key (Mohan).
5. **B-6 scheduled.** The FC conversation-history S3 archive has a dated schedule entry + a forcing mechanism that fires before Freshworks decommission (irreversible deadline made impossible to forget).

## Success Criteria

- SC-001: Fork CI workflow on `mohan-n-swamy/chatwoot-public` completes green at 4.12.1 baseline: rspec suite (449 specs, 0 failures, ≤6 pending) including retrofit-policy + privilege-escalation specs, plus container image build pushed to registry with digest recorded.
- SC-002: Ops repo CI completes green: bot pytest suite (≥185 tests, verified locally 2026-06-12), bot docker image build, import-tooling smoke.
- SC-003: Overlay-freeze G-guard proven by seeded red: a test commit touching `overlay/app/**` makes CI fail; revert restores green.
- SC-004: `docker build` of the bot succeeds locally from a clean checkout (data/ fix) and compose references the real network name.
- SC-005: From the VPS, `git fetch` of the private fork succeeds via deploy key (read-only).
- SC-006: AR_ENC keys retrievable from the secret location; pg_dump schedule visible on VPS cron/systemd; restore test executed once with row-count evidence.
- SC-007: PLAN-INDEX contains zero stale statuses and a 17-row conflict-resolution table; auditor `audit_log_read` ruling recorded as APPROVED 2026-06-11.
- SC-008: 4 ADR corrections + MEMORY D-003 amendment + STATUS.md rewrite all committed.
- SC-009: B-1 exporter passes unit tests against fixture payloads; `--dry-run` works without a key; triage CSV columns match the Week-0 blocker question (rule count, type, schedule).
- SC-010: B-6 schedule entry exists with owner + deadline + automated reminder; verified firing mechanism (not honor-system).
- SC-011: Bot boot initialises error tracking (test asserts init called); 3 health metrics emitted in code paths (SLA evaluator heartbeat, audit write rate, assignment latency) — fork side verified present or ticketed to R2 with rationale.
- SC-012: Independent Codex review of all R0 diffs returns no CRITICAL/HIGH finding unaddressed. Triage table committed at `specs/001-r0-foundation/codex-review.md`.
- SC-013: Rails Sidekiq job dashboard reachable by admin users (Overlay admin role) via `/sidekiq` — OR explicitly deferred to R2 with a named task entry. (DEFERRED: R2 T-010 — requires VPS production deploy; R0 scope is CI-proven baseline only. Deferral rationale: dashboard access requires live Rails + Sidekiq co-running on VPS, which is a post-R1 state.)

## User Scenarios

### P1 — revival baseline proven
- **Given** the fork at 4.12.1 with overlay integrated, **When** CI runs on main, **Then** the full suite is green and a registry image with pinned digest exists — proving the Apr-13 baseline still stands before the R1 rebase risks it.

### P2 — drift cannot recur
- **Given** the two-source-of-truth tax already paid twice, **When** anyone commits to `overlay/app/**`, **Then** CI fails loudly with the ruling text.

### P3 — irreversible deadline protected
- **Given** Freshworks decommission will destroy FC history, **When** R6 approaches, **Then** the B-6 forcing mechanism has already fired and the archive is verified before decommission is possible.

## Requirements

- FR-001: Fork CI MUST run rspec + retrofit-policy + escalation suites and build+push an image with digest on every push to main/overlay branches.
- FR-002: Ops CI MUST run bot pytest, build bot image, and smoke import tooling on every push.
- FR-003: This repo's CI MUST fail on any change under `overlay/app/**` (frozen artifact).
- FR-004: Bot Dockerfile MUST build from clean checkout; compose MUST join the real external network.
- FR-005: VPS MUST authenticate to the private fork via dedicated read-only deploy key.
- FR-006: AR_ENC keys + scheduled pg_dump + restore-test evidence MUST exist outside the serving host's honor-system.
- FR-007: PLAN-INDEX MUST carry the resolved-by table for all 17 conflicts; docs corrected per audit §5/§10.
- FR-008: B-1 exporter MUST pull automation type-2 rules and emit a triage CSV; MUST degrade gracefully without API key.
- FR-009: B-6 MUST have a non-honor-system reminder bound to the decommission gate.
- FR-010: Every R0 code change MUST pass through Codex independent review before close.

## Key Entities

- **Fork**: `mohan-n-swamy/chatwoot-public` @ b757518 (4.12.1 base + overlay).
- **Ops repo**: this repo (export/import/bot tooling + docs).
- **Bot**: `tools/chatwoot-bot/` (FastAPI port; prod twin is Node/TS `freshchat-bot`).

---

## Fable Review — 2026-06-12

**Verdict:** SHIP_WITH_FIXES · Completeness 7/10 · Risk 3/10

### Critical gaps (fix before claiming R0 clean)

1. **SC-002 test floor mismatch** — spec.md line 22 says `≥176 tests` but STATUS.md R0 CI run shows 159. Recount current tests; reconcile SC-002 floor to actual count or document which tests were removed and why.
2. **Sidekiq dashboard uncovered** — spec End-State prose (line 14) promises "Rails job dashboard reachable by admins" but no FR/SC/task enforces it. Either add SC-013 mapped to T-004/T-005 with evidence, or explicitly downgrade to R2 with a named deferral.
3. **T-009 Codex scope undefined** — FR-010/SC-012 says "all R0 diffs" but no task defines the diff corpus or where the triage table is committed. Add a file path (e.g. `specs/001-r0-foundation/codex-review.md`) so findings are durable.

### Missing items

- T-008 B-6 forcing mechanism: launchd plist loaded + fired-once proof needed (config proof ≠ firing proof)
- Secret location: FR-006 says "outside serving host" but macOS Keychain on developer laptop is not prod-grade; risk accepted or mitigated should be explicit
- No T-005 rollback checklist if VPS change leaves pg_dump misconfigured

### Security notes

- HMAC bot-webhook contract for 4.13+ knowingly broken, deferred to R2 — not surfaced as explicit constraint in this spec; add a "Known deferral" note so R1/R2 authors don't assume it is done
- SAML CI uses synthetic AR_ENC keys — add a note that prod key rotation is out of CI scope and handled separately
- `send_default_pii=False` in sentry init is correct but SC-011 doesn't assert the kwarg value; one-line test addition would close the DPDP gap

### Recommendation

Minimum fixes before next R0 review: (1) recount pytest, fix SC-002 floor, (2) add/downgrade Sidekiq SC, (3) commit Codex triage table path. Low effort (~30 min). Cross-spec synthesis: `docs/spec-review-2026-06-12.md`.
