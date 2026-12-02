# Plan: R2 — bot rewire onto Chatwoot agent-bot webhooks

**Spec**: ./spec.md
**Status**: active — D-001 RULED 2026-06-12: **A (adapter in prod TS bot)**, by Mohan

## D-001 — which codebase carries the rewire (BLOCKING)

Plan 06 (2026-04-12) specified a from-scratch Python/FastAPI bot (`tools/chatwoot-bot`, built to Apr-12 snapshot, now ~40 prod commits behind per audit §6). The **derisk directive (2026-06-11) supersedes plan 06 where they conflict**: "only production-tested code ships at cutover. As of now, only prod `selfhost/freshchat-bot` logic is tested." The same principle that demoted the overlay to Phase B applies to the Python port — it is spec-tested only, zero production traffic.

| | **A. Chatwoot adapter inside prod TS bot** (recommended) | B. Python port to parity |
|---|---|---|
| Derisk fit | The shipped code IS the production-tested code; only the transport layer is new | Whole bot is new code; shadow-run is the only proof |
| Drift | Vanishes — nothing to port, prod commits land in the same repo | 40-commit hole to close NOW + every future prod commit re-opens it until cutover |
| Blast radius | Touches the live bot repo (mitigate: adapter = separate entrypoint/route + env-gated second deployment; zero shared-path changes without tests) | Zero risk to live service |
| Work shape | Webhook ingress (HMAC, payload mapping) + outbound Chatwoot API client + lifecycle mapping (assignment/handover semantics) | Close drift list (§6 MISSING/PARTIAL/WRONG) + same webhook work anyway |
| Existing assets | Prod pipeline, prompts, guards, tests, 2026-06-03 live prompt | 159 passing pytest + plan-06 architecture doc |
| Long-term | One bot codebase through cutover; Python port frozen as design artifact (same ruling shape as overlay/) | Two implementations until decommission; parity guard load-bearing forever |

**RULED: A (Mohan, 2026-06-12).** Both options need the identical Chatwoot-side work (HMAC, payload shapes, API client, shadow harness); A skips the drift-closing work and ships proven logic. B's only edge is zero live-repo risk — mitigated in A by adapter isolation + the existing prod test suite.

## Technical Context (common to both paths)

- Chatwoot side: v4.14.2-base fork (mirror main `a9649fa`); agent-bot API + signed webhooks (#13892), payload deltas (#14001/#14002/#13975), status-regression guard (#14149-class), `SAFE_FETCH_ALLOW_PRIVATE_NETWORK` for private webhook targets
- Bot canon: `../selfhost/freshchat-bot` (TS/Express, live; prompt `src/prompts/system-prompt.ts` last 2026-06-03)
- Dev instance: docker compose on VPS from `ghcr.io/mohan-n-swamy/chatwoot-public@sha256:8cd70313…` — R3-lite footprint, NOT production serving; needs pg(vector)+redis
- Contract reference: `docs/superpowers/plans/06-bot-rewire.md` §1 (webhook contract, written pre-#13892 — re-verify every shape against the live instance)
- Parity guard: pattern exists (`chatwoot-upstream-watch.sh` + launchd); parity scope list in audit §6 "Process fix"

## Approach (phases, path-A wording; B differs only in phase 2 host)

1. **Contract fixtures first**: stand up dev Chatwoot from the R1 image; provision an agent bot; capture REAL signed payloads for all 5 event types → fixture corpus (SC-002 ground truth).
2. **Transport adapter**: webhook ingress with HMAC verify (SC-001) + payload→internal-shape mapper + outbound Chatwoot Application API client (reply, private note, status, assignment) (SC-003).
3. **Lifecycle mapping**: NEVER_INTERRUPT_HUMAN on `conversation.meta.assignee`; reopen/status-change handling; out-of-order webhook tolerance (SC-004, SC-008).
4. **Golden-case guard suite**: derive from prod behavior incl. partner_order Codex contract (SC-004).
5. **Shadow harness** (audit-§9 gap): traffic tee + divergence evaluator + report (SC-005), gate definition + first report (SC-006).
6. **Parity guard**: scheduled diff of canon surfaces, seeded-drift proof (SC-007).
7. **Runbooks + close-out** (SC-009/010).

## Source Structure

- Path A: adapter lives in `freshchat-bot` repo (new `src/integrations/chatwoot/` + separate entrypoint); ops repo keeps spec/runbooks; `tools/chatwoot-bot` frozen w/ ruling note.
- Path B: work lands in `tools/chatwoot-bot`; drift-closing tasks prepended from audit §6 list.

## Complexity / risks

- Live-repo risk (A): mitigated by adapter isolation + env-gated second instance; no Freshchat-path edits without prod tests green.
- Dev-instance scope creep: R2 needs a THROWAWAY Chatwoot, not the R3 production deploy — keep compose minimal, document teardown.
- Shadow tee at Freshchat side: mirroring real traffic into Chatwoot needs an ingest shim (Freshchat webhook → Chatwoot API as incoming message) — that shim is shadow-only tooling, not cutover code.
- WhatsApp channel semantics differ on dev (no real WABA) — fixtures + API-channel inbox approximate; WABA-specific behaviors (24h window, templates) get verified at R4/cutover rehearsal, named out of scope here.
