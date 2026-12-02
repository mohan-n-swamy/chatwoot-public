# Upstream rebase playbook — chatwoot-public

**Written from**: R1 rebase v4.12.1-era → v4.14.2, executed 2026-06-11 (specs/002-r1-rebase).
**Canonical repo**: `mohan-n-swamy/chatwoot-public` (mirror; org_bot account is Actions-flagged, secondary).

## History model (post-R1)

R1 fixed the fork's biggest structural debt: the old fork had NO upstream git
history (first commit `11030fe` was a parentless squash of base + overlay).
R1 reconstructed onto the real upstream tag, so the fork is now
`v4.14.2 + N overlay commits`. **R2+ are normal rebases**:

```
git fetch upstream tag vX.Y.Z --no-tags
git rebase --onto vX.Y.Z <current-base-tag> main
```

Pre-R1 history preserved on branch `backup-pre-r1`.

### Forensic note (how the true base was found, if ever needed again)
The squash tree was NOT tag v4.12.1 — it was upstream develop `de0bd8e`
(2026-04-10). Found by minimizing `git diff --name-only <candidate> 11030fe`
over `git rev-list v4.14.2 ^v4.12.1 --before/--after` candidates. If a future
reconstruction is needed, that's the method (981 files vs tag → 525 vs true
base; overlay-only delta = 172 files).

## Pre-rebase checklist

1. `git branch backup-pre-rN main` — push it to the mirror before anything.
2. Read the upstream release notes + scan merged PRs for the window
   (`gh pr list -R chatwoot/chatwoot -s merged --search "merged:>YYYY-MM-DD"`).
3. Grep upstream diff for the overlay's hook surfaces (see Hook inventory).
4. Single-jump to the target tag — staging through intermediate releases
   doubles conflict work for zero de-risk (R1 ruling).

## Hook inventory (what the overlay touches — re-verify EVERY rebase)

| Surface | Overlay artifact | Detach guard |
|---|---|---|
| `AutoAssignment::AssignmentService#find_available_agent` (v2) | `Overlay::AutoAssignment::V2CapacitySelection` prepend | spec/overlay/integration/capacity_auto_assignment_spec.rb |
| `AutoAssignment::AgentAssignmentService#find_assignee` (legacy) | `Overlay::AutoAssignment::LegacyCapacitySelection` prepend | same spec |
| prepend wiring | `config/initializers/overlay_capacity_assignment.rb` | ancestors assertions in same spec |
| `Conversation` | SLA associations + audited macro only (NO assignment prepend since R1) | rspec |
| 13 models | `audited` macros + overlay has_manys | spec/overlay/models |
| 19 upstream policies | overlay `has_permission?` gates woven in | policy retrofit gate in CI |
| `config/routes.rb` | `namespace :overlay` block + SAML callback routes (top of file) | rspec routing |
| `Gemfile` | trailing overlay block (audited/business_time/devise_saml_authenticatable; rolify REMOVED in R1) | bundler frozen check in CI |

History: v4.14.2 DELETED `Conversation#auto_assign_agent` (the R0-era hook).
If CI's capacity integration spec fails post-rebase, assume upstream moved
the selection surface again — find the new one before touching the spec.

## Conflict map from R1 (expect similar shapes)

| File | Conflict | Resolution pattern |
|---|---|---|
| `app/models/account.rb` | upstream extracted `SETTINGS_PARAMS_SCHEMA` → `AccountSettingsSchema` concern | take upstream structure, re-insert 11-line overlay block after includes |
| `app/policies/macro_policy.rb` | upstream tightened global-macro semantics | merged contract: global → admin-only; non-global → author AND (admin OR macro_manage) |
| `Gemfile.lock` | always | take upstream's lock, re-resolve in `ruby:3.4` docker on VPS: `bundle _2.5.16_ lock` (no local ruby; match upstream `.ruby-version` + lock's BUNDLED WITH) |
| `enterprise/**` (delete/modify ×~80) | fork deletes dir, upstream keeps changing it | `git rm` them all + `git rm -r enterprise/` for files upstream ADDED since (no conflict, arrive silently) |
| `.github/workflows/*` (upstream's) | same | `git rm`; also check for NEW upstream workflows (R1: `ghsa-linear-sync.yml` arrived silently) |
| `db/schema.rb` | **THE R1 LANDMINE** | `db:schema:load` calls `assume_migrated_upto_version`: every migration with version ≤ the schema's version is marked migrated WITHOUT running. Once the upstream schema version passes the overlay timestamps (it did at v4.14.2: 20260525 > 202604xx), overlay migrations silently never run → 448 cascade failures (`PG::UndefinedTable: overlay_custom_roles`, audits, …). **Rule: after every rebase, regenerate db/schema.rb with the overlay tables baked in** (take upstream's schema.rb in the conflict, then on VPS: throwaway pgvector:pg14 + `ruby:<exact .ruby-version>` container, `bundle install` + `db:create db:schema:load db:migrate db:schema:dump`, commit the dump). The fork OWNS schema.rb from R1 on. Docker image tag must match `.ruby-version` exactly — `ruby:3.4` floats to 3.4.9 and bundler refuses. |
| Gemfile pins | keep upstream's pins (R1 reverted fork's audited/omniauth-saml pin drift); overlay gems stay as trailing block |

## Deploy gates that arrived in v4.14.2 (set BEFORE serving traffic)

- `WHATSAPP_APP_SECRET` env — without it inbound WhatsApp webhooks 401
  (#14280 HMAC X-Hub-Signature-256 validation).
- Agent-bot webhooks are HMAC-signed `X-Chatwoot-Signature` (#13892; secrets
  backfilled by migration) and payload shapes changed (#14001/#14002/#13975:
  `changed_attributes` in conversation_updated, conversation_status_changed
  dispatch, webhook on bot assignment). **R2 TASK (bot rewire, ops repo
  tools/freshchat-bot-v2): verify signature in the bot + retest payload
  parsing against a live fork instance.** Until then bot-side is undone by
  design (derisk directive: bot ships as faithful prod port).
- `SAFE_FETCH_ALLOW_PRIVATE_NETWORK=true` if the bot webhook target is on a
  private network — SafeFetch SSRF filter blocks private IPs by default.
- Set `reporting_timezone` per account or reporting rollups accumulate in UTC
  (#13796/#13798; read path #13797 still open upstream).
- SAML CI/test needs AR_ENCRYPTION env (already in fork workflow).

## Post-rebase verification order

1. `git merge-base HEAD vX.Y.Z` == tag commit.
2. Overlay-path diff vs backup branch == empty
   (`git diff backup-pre-rN HEAD -- spec/overlay 'app/**/overlay*' db/migrate config/initializers/overlay*`).
3. `ruby -c` every hand-merged file.
4. Clean-room greps: `Enterprise::` in app/ lib/ config/ = 0 (except
   comments), `enterprise/` dir absent, `rolify|resourcify|has_role` = 0.
5. Push branch to mirror → `gh workflow run ci.yml --ref <branch>` (CI only
   auto-triggers on main) → full rspec + policy/escalation gate + GHCR image.
6. Cherry-picks land AFTER the rebase run is green (isolate failures).
7. Main move is a history rewrite relative to old main the first time after
   R1; afterwards fast-forward. Always keep `backup-pre-rN` on the mirror.

## Cherry-pick ledger (open upstream PRs we carry)

| PR | What | R1 commit |
|---|---|---|
| #13536 | /meta single COUNT query | perf: merge /meta conversation COUNT queries — **MERGED upstream 2026-06-11, drop carry at next rebase** |
| #14214 | contact_inbox.with_lock WhatsApp dup-conversation race | fix: prevent duplicate conversations |
| #9117 | Active Storage provider-migration rake | feat: Active Storage provider-migration rake task |
| #13823 | reusable attachments | feat(api): reusable attachments (schema.rb hunk intentionally dropped) |

On every rebase: check if any merged upstream (then drop our carry), and
re-check the watch list (#13024 CE capacity routing! · #12194 team perms ·
#13797 rollup read · rondelinga reporting suite · #14149/#14544 status-flap).

Weekly G-guard: launchd `in.operator.chatwoot-upstream-watch`
(Mon 10:05, script `~/.local/bin/chatwoot-upstream-watch.sh`) alerts to
`~/.local/state/chatwoot-upstream-ALERT` on threat-PR/carry merges + new
release tags — armed 2026-06-12; first run caught #13536's merge.

## Gotchas

- rtk mangles `git diff` stdout — pipe through `rtk proxy git diff ...` when
  output feeds `git apply`.
- husky pre-commit hook path is broken in fresh clones (`.husky/_/husky.sh`
  absent) — commit with `--no-verify` (gitleaks still runs from global hook).
- Mirror CI workflow only triggers on push to main / PRs to main —
  feature branches need `gh workflow run ci.yml --ref <branch>`.
- PR cherry-picks: take `git diff $(git merge-base v<tag> pr-NNN)..pr-NNN`,
  apply with `-3`; PR bases drift from release tags (R1: message_builder
  conflicted with v4.14.2 voice-message changes).
