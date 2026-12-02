# Feature: R1 — fork rebase v4.12.1 → v4.14.2

**Status**: closed 2026-06-11 — all SC proven (see tasks.md + STATUS.md)
**Created**: 2026-06-11
**Input**: Rebase chatwoot-public to upstream v4.14.2 (single jump) + behavioral gates + license remediations + CE cherry-picks, CI-proven on the canonical mirror.

> WHAT and WHY only — NO tech stack, frameworks, APIs, or code. That lives in plan.md.

## End-State

`mohan-n-swamy/chatwoot-public` main sits on upstream **v4.14.2** base with all Community overlay work replayed on top, proven by a green CI run on the mirror (full rspec excl. spec/enterprise + policy-retrofit gate + escalation gate + GHCR image). The capacity-routing overlay hooks the **rewritten** `AutoAssignment::AssignmentService` (Redis claim-lock surface) and a spec proves the prepend still fires. The three license-audit remediations are gone from the tree (no stray `Enterprise::AuditLog` initializer, no rolify, audit-log UI hits the real overlay route; dead routes removed). Four CE cherry-picks (#13536, #14214, #9117 migrator, #13823) are applied with their specs green. Deploy-time env gates (`WHATSAPP_APP_SECRET`, per-account `reporting_timezone`, agent-bot HMAC contract) are recorded in `runbooks/upstream-rebase-playbook.md`, which now exists, written from this rebase's actual conflict log — so R2+ rebases follow a paved road. Ops repo STATUS/spec updated; both worlds (ops repo + fork mirror) pushed.

## Success Criteria

- SC-001: `git merge-base <rebased-main> v4.14.2` == the v4.14.2 tag commit — fork base IS v4.14.2; all overlay commits replayed (no overlay file content lost vs pre-rebase tree: `git diff` of overlay-owned paths vs pre-rebase snapshot = empty or explained line-by-line).
- SC-002: Fork mirror CI run green: full rspec (excl. spec/enterprise) 0 failures on the rebased branch.
- SC-003: Policy-retrofit gate + escalation gate green in the same CI run; GHCR image published for the rebased sha.
- SC-004: A spec proves capacity-routing prepend executes under the NEW `AutoAssignment::AssignmentService` Redis-claim path (test fails if the hook detaches).
- SC-005: Agent-bot webhook contract delta documented (HMAC `X-Chatwoot-Signature` + payload-shape changes #14001/#14002/#13975) in the rebase playbook with a named R2 task for bot-side verification — no silent drift.
- SC-006: `WHATSAPP_APP_SECRET` + `reporting_timezone` deploy gates recorded in the playbook + deploy env template; absence documented as 401-webhooks / empty-rollups failure modes.
- SC-007: License remediations verified by grep: `Enterprise::AuditLog` refs in config/ = 0; `rolify|resourcify|has_role` in app/ lib/ Gemfile = 0 (lockfile regenerated); audit-log UI calls `/overlay/audit_logs` (no dangling `/audit_logs`); dead routes (routes.rb:96,108 per audit) removed.
- SC-008: Cherry-picks #13536, #14214, #9117 (rake migrator), #13823 applied; their accompanying specs pass in CI.
- SC-009: #14440 Active Storage hardening present post-rebase (file-level check vs upstream v4.14.2).
- SC-010: `runbooks/upstream-rebase-playbook.md` exists, contains the actual conflict map encountered + resolution per file + the next-rebase checklist.

## User Scenarios

### P1 — rebase lands, CI proves nothing broke
- **Given** fork main on v4.12.1 base with Community overlay commits, **When** the single-jump rebase to v4.14.2 completes and pushes to the mirror, **Then** CI runs the full suite + gates green and publishes an image.

### P1 — capacity routing survives the assignment rewrite
- **Given** upstream rewrote `AutoAssignment::AssignmentService` with Redis claim locks, **When** a conversation is auto-assigned on the rebased branch, **Then** the overlay capacity check still gates the assignment (spec-proven).

### P2 — legal remediations closed
- **Given** the 2026-06-11 license audit's M/M/L remediations, **When** R1 merges, **Then** all three greps return clean and the audit report addendum notes closure.

### P3 — next rebase is cheaper
- **Given** this rebase's conflict log, **When** R2+ rebases happen, **Then** the playbook's checklist covers env gates, known conflict files, and verification order.

## Requirements

- FR-001: Rebase MUST be a single jump to v4.14.2 (no 4.13 staging).
- FR-002: Overlay-owned migrations/models/policies MUST survive content-identical unless an upstream change forces an explained edit (each explained in the playbook).
- FR-003: Conflict resolutions MUST NOT copy `enterprise/` code into CE paths (clean-room holds).
- FR-004: Cherry-picks MUST be applied as distinct commits citing the upstream PR number.
- FR-005: All work happens on a branch; mirror main only moves after CI green.
- FR-006: Bot-side webhook changes are OUT of R1 scope — documented as R2 task only (derisk directive: bot = faithful prod port).

---

## Fable Review — 2026-06-12

**Verdict:** SHIP · Completeness 9/10 · Risk 3/10

### Minor gaps (non-blocking)

1. **SC-004 CI proof link** — T-007 is checked green but SC-004 evidence entry in tasks.md links to "CI run" without a URL or SHA. Durable CI link recommended for audit trail.
2. **SC-005 HMAC deferral** — SC-005 records only the upstream webhook delta, not the full bot-side verification status. Add an explicit note: "bot-side HMAC verify against 4.13+ payload shape = R2 T-001; R1 closes the fork side only."
3. **schema.rb landmine** — fork owns schema.rb; overlay tables baked in. This is documented in the playbook but not in the spec. Worth a one-line FR note so future rebases don't accidentally clobber overlay tables.

### Security notes

- HMAC bot-webhook contract for 4.13+ knowingly deferred to R2. Ensure R2 spec SC-008 gates on this before any live WhatsApp traffic routes to the new fork image.
- Legal remediations (FR-007 scope) correctly scoped; verify grep evidence is committed at a known path.

### Recommendation

R1 is clean. No blocking gaps. Optional: add SC-004 CI URL + SC-005 deferral note for audit durability (~15 min). Cross-spec synthesis: `docs/spec-review-2026-06-12.md`.
