# Plan: R1 — fork rebase v4.12.1 → v4.14.2

**Spec**: ./spec.md
**Status**: draft

## Technical Context
- Language/version: Ruby 3.4.4 / Rails 7.1.5.2 (unchanged across the jump — audit §7), Vue 3 frontend
- Repos: canonical mirror `mohan-n-swamy/chatwoot-public` (ssh); upstream `chatwoot/chatwoot` tag v4.14.2; local working clone (fresh, both remotes)
- Testing: fork CI workflow (rspec excl. spec/enterprise, pgvector/pg14 service, policy + escalation gates, GHCR build) — already green at 1acbe01 baseline
- Constraints: clean-room (never resolve conflicts by copying enterprise/), org_bot account flagged (CI runs on mirror only), workflow-file pushes need org_bot token or user push

## Approach

1. **Setup**: fresh clone from mirror (ssh), add `upstream` remote, fetch tag v4.14.2. Snapshot pre-rebase overlay tree (`git diff` baseline for SC-001).
2. **Identify overlay commit range**: fork-point vs v4.12.1 → list of overlay commits to replay.
3. **Rebase** `--onto v4.14.2` on branch `r1/rebase-v4.14.2`. Resolve per conflict map (audit §7): contact_policy EOF · custom_attribute_definition_policy ADD/ADD (#14392) · macro_policy semantics · Gemfile/lockfile · schema.rb regenerate, overlay migrations re-stamped after upstream's 22 new ones if collision.
4. **Re-hook capacity routing** (SC-004): read new `auto_assignment/assignment_service.rb` + jobs (#14495/#14500/#13780), move prepend/patch to the new surface, write/adapt the detach-proof spec.
5. **License remediations** (SC-007): delete stray `config/initializers/audited.rb` enterprise literal; drop rolify from Gemfile + regen lock; fix audit-log UI route → `/overlay/audit_logs`; remove dead routes.rb lines.
6. **Cherry-picks** (SC-008): #13536, #14214, #9117 rake migrator, #13823 — distinct commits, PR number in message. Sequence AFTER rebase green to isolate failures.
7. **CI** (SC-002/003/009): push branch to mirror, run workflow; iterate to green; verify #14440 files vs upstream; fast-forward main.
8. **Playbook** (SC-005/006/010): write `runbooks/upstream-rebase-playbook.md` in ops repo from the actual conflict log; record env gates + bot R2 task; update STATUS.md + tick spec.

## Source Structure
- Fork work: local clone (e.g. `/tmp/fork-r1`) → branch `r1/rebase-v4.14.2` → mirror
- Ops repo: `specs/002-r1-rebase/`, `runbooks/upstream-rebase-playbook.md`, `STATUS.md`

## Complexity / risks
- Assignment-service rewrite is the concentrated risk (overlay hook surface moved) — mitigated by SC-004 detach-proof spec.
- Upstream 22 new migrations vs overlay_* timestamps — schema.rb conflict noise; regenerate, don't hand-merge.
- spec/enterprise still excluded (102 load errors baseline) — unchanged posture.
- CI minutes on mirror free tier — batch pushes, don't iterate per-commit.
