# Feature: R2 — bot rewire onto Chatwoot agent-bot webhooks

**Status**: active — D-001 ruled A (adapter in prod TS bot), 2026-06-12
**Created**: 2026-06-12
**Input**: Rewire the proven WhatsApp bot onto the Chatwoot agent-bot webhook contract (v4.14.2: HMAC-signed, new payload shapes), shadow-run-proven, per the derisk directive.

> WHAT and WHY only — NO tech stack, frameworks, APIs, or code. That lives in plan.md.

## End-State

A bot service answers Self-Hosted Organization WhatsApp conversations through a live Chatwoot instance exactly the way the production freshchat-bot answers them through Freshchat today. Concretely:

- Chatwoot delivers `message_created` / `conversation_created` / `conversation_updated` / `conversation_status_changed` events to the bot; the bot **verifies the HMAC `X-Chatwoot-Signature` on every delivery** and rejects unsigned/forged payloads.
- The bot's replies, escalations (private note + team assignment + status flip), resolutions, guard blocks (AUTH_GATE, PARTNER_ORDER, REPORT_SUPPRESSION, READ_ONLY, NEVER_INTERRUPT_HUMAN), and intent routing are **behaviorally identical to prod freshchat-bot** — proven, not asserted, by a shadow-run divergence evaluation over real traffic with a measured match rate meeting the cutover gate (≥99% on guard/escalation decisions).
- The behaviors prod gained since the April port snapshot (the audit §6 drift list: EVAL routing matrix, conversation_reopen handling, counter clearing + TTL, outside-hours offline message, escalation dedup ordering, ceilings 6/3, sonnet-4-6 model, no app-nudge, prompt caching, etc.) are present — because the shipped bot IS or faithfully tracks the prod logic, not an aging snapshot of it.
- Until cutover, a **recurring parity guard** compares prod bot constants/prompt-structure/env surface against the rewired bot and alerts on drift — closing the "port rots silently" failure mode for good.
- The webhook contract, env gates (`SAFE_FETCH_ALLOW_PRIVATE_NETWORK`, agent-bot secret provisioning), and shadow-run procedure are documented in a runbook; ops repo spec/STATUS updated; everything pushed.

## Success Criteria

- SC-001: HMAC verification proven by test: valid signature accepted; tampered payload, missing header, and wrong-secret cases all rejected with 401 — and a live Chatwoot instance's real deliveries pass verification.
- SC-002: Payload-shape compatibility proven against a LIVE v4.14.2-base Chatwoot (not fixtures alone): bot correctly parses `message_created`, `conversation_created`, `conversation_updated` (with `changed_attributes`), `conversation_status_changed`, and bot-assignment webhooks (#13892/#14001/#14002/#13975 shapes).
- SC-003: End-to-end happy path on the live instance: inbound WhatsApp-style message → bot reply lands in the conversation; escalation path → private note + open status + team assignment visible via Chatwoot API.
- SC-004: All five guard rules fire identically to prod on a golden-case suite derived from prod behavior (incl. the Codex-fixed partner_order contract); NEVER_INTERRUPT_HUMAN proven against Chatwoot assignee semantics.
- SC-005: Shadow-run harness EXISTS and RUNS: same real conversation stream evaluated by prod bot and chatwoot bot, divergence report generated with per-category match rates (reply intent, guard decision, escalate/resolve action). This is the audit-§9 gap closed.
- SC-006: Shadow-run gate: ≥1 week of shadow traffic, ≥99% match on guard + escalation decisions, every divergence dispositioned (bot bug / acceptable delta / prod bug) in the report. (Execution may extend past this spec's build window; the harness + gate definition + first divergence report are in scope.)
- SC-007: Parity guard mechanized: scheduled job diffs prod-bot canon surfaces (constants, prompt section list, env keys, intent taxonomy) against the rewired bot and writes an alert on drift; seeded-drift test proves it fires.
- SC-008: Bot rejects work when it shouldn't act: assigned-to-human conversations dropped, signature failures logged + alerted, replay of a stale webhook (out-of-order status) does not regress conversation state (#14149-class).
- SC-009: Deploy/runbook artifacts: agent-bot provisioning (secret, webhook URL, `SAFE_FETCH_ALLOW_PRIVATE_NETWORK`), shadow-run procedure, and rollback (bot off = conversations fall to human queue) documented in `runbooks/`; .env.example complete.
- SC-010: D-001 decision recorded with rationale in plan.md + STATUS; the not-chosen codebase's status updated honestly (frozen or parity-tracked) so no second source of truth re-emerges.

## User Scenarios

### P1 — customer gets the same bot, different plumbing
- **Given** a WhatsApp customer messages in, **When** Chatwoot delivers the signed webhook, **Then** the bot replies with the same answer prod would give, in-conversation, within latency budget.

### P1 — human takeover is sacred
- **Given** an agent is assigned to the conversation, **When** further messages arrive, **Then** the bot stays silent (NEVER_INTERRUPT_HUMAN on Chatwoot assignee semantics).

### P1 — escalation lands with context
- **Given** the bot decides to escalate, **When** it acts, **Then** the conversation opens to the right team with a private note carrying OMS/CRMPortal links, deduped, inside operating hours.

### P2 — shadow-run proves equivalence
- **Given** prod traffic mirrored to both bots, **When** the divergence report runs, **Then** match rates per category are measured and every divergence is dispositioned.

### P2 — drift cannot rot silently
- **Given** prod bot ships a new commit, **When** the weekly parity guard runs, **Then** drift in canon surfaces raises an alert before it becomes a 40-commit hole again.

## Requirements

- FR-001: Bot MUST verify `X-Chatwoot-Signature` HMAC on every webhook; no unsigned path in any environment.
- FR-002: Bot MUST NOT act on conversations assigned to a human (assignee non-null, not the bot).
- FR-003: Bot READ_ONLY constraint holds: no cancellation/reschedule/refund mutations against ORG systems.
- FR-004: Domain logic canon = prod `selfhost/freshchat-bot`; any divergence from prod behavior is a defect unless dispositioned in the shadow report.
- FR-005: Phase A posture (derisk directive): bot + stock CE only; no overlay-feature dependencies in the bot path.
- FR-006: Live-instance testing happens on a dev Chatwoot (GHCR R1 image), never against any production WhatsApp number.
- FR-007: Secrets (agent-bot token, HMAC secret, LLM keys) never committed; .env.example documents every key.
- FR-008: Patient PII routing to Anthropic MUST operate under the approved DPA posture (approved 2026-06-12 by Mohan). Data minimisation: only conversation text and extracted intent routed to LLM; no OMS order IDs, phone numbers, or patient identifiers in the LLM payload unless necessary and minimised. STT features (Groq) MUST NOT ship until a separate DPA review is complete.

## Success Criteria (additions)

- SC-011: Pre-deploy DPDP gate: confirm DPA posture documented in runbook; automated PII-field redaction test proves phone numbers and OMS order IDs are stripped before LLM call (or explicitly carried with minimisation rationale in the task). Bot MUST NOT process STT input until SC-011 Groq DPA addendum passes.

---

## Fable Review — 2026-06-12

**Verdict:** SHIP_WITH_FIXES · Completeness 7/10 · Risk 6/10

### Critical gaps (fix before claiming R2 ready)

1. **DPDP absent from spec** — R2 routes real patient WhatsApp conversations (including OMS order data, phone numbers, health test names) through the Anthropic Claude API. No FR/SC/task in this spec addresses: (a) data minimisation before LLM call, (b) DPA/terms acceptance record, (c) per-type PII routing rules. SC-011 or FR-008 MUST state the DPDP posture explicitly (approved 2026-06-12 per Mohan — document it here so future auditors see it, not just STATUS.md). Leaving this out means the next reviewer can't tell if DPDP was addressed or skipped.
2. **SC-006 sub-tasks missing** — Shadow-run gate is a 1-week minimum with ≥99% match required, but SC-006 has zero tasks. The tasks.md should break this into: (a) harness deployment, (b) monitoring dashboard, (c) divergence review checkpoint, (d) cutover decision. Without tasks, "shadow run done" will be honor-system.
3. **VPS RAM gate absent** — R2 adds a new always-on bot process co-resident with Open Brain (Postgres + pgvector + MCP server) on the same Vultr VPS. No SC checks that RAM headroom exists before deploy; no rollback condition if OOM kills Postgres. Add a pre-deploy RAM check SC or explicitly document the risk acceptance.

### Missing items

- FR-004 says "canon = prod selfhost/freshchat-bot" but gives no reference path. Add the absolute path so it's durable: `~/code workshop/claude projects/Self-Hosted Organization/selfhost/freshchat-bot/`.
- SC-007 parity-guard mechanism: does this run in the ops repo CI or as a launchd job on VPS? The "scheduled job" description is ambiguous — spec should commit to a host so it doesn't evaporate at deploy time.
- No FR for rate-limiting / back-pressure from Chatwoot webhook delivery. If bot lags, Chatwoot retries accumulate. A FR stating retry dedup / idempotency expectation would close this.

### Security notes

- **HMAC timing-safe compare**: prior session fixed `body.decode('utf-8', errors='replace')` in the FastAPI bot (ea2b4c0). Confirm the same fix is in the TS rewired bot path or add a verification task.
- SC-001 HMAC test is well-specified (accept/tamper/missing/wrong-secret matrix) — this is correct, keep it.
- FR-005 "Phase A: no overlay-feature deps in bot path" is a clean-room boundary. SC should verify this with a grep at test-time, not just declare it.

### Recommendation

Minimum before R2 build starts: (1) add FR-008/SC-011 for DPDP posture with the approved decision, (2) break SC-006 into ~4 tasks, (3) document VPS RAM gate or risk acceptance. Medium effort (~45 min). Cross-spec synthesis: `docs/spec-review-2026-06-12.md`.
