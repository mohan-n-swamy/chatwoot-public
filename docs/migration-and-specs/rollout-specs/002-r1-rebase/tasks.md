# Tasks: R1 — fork rebase v4.12.1 → v4.14.2

**Spec**: ./spec.md · **Plan**: ./plan.md

- [x] T-001 Fresh clone from mirror + upstream remote + fetch v4.14.2; snapshot pre-rebase overlay tree (SC-001 baseline) — /tmp/fork-r1; snapshot = branch `backup-pre-r1` (pushed to mirror)
- [x] T-002 Identify overlay commit range vs v4.12.1 fork point — STRUCTURAL FINDING: fork had NO upstream history (root commit 11030fe = parentless squash); true base = upstream develop `de0bd8e` (2026-04-10), found by minimal-tree-diff search (981 files vs tag → 525 vs de0bd8e; overlay delta = 172 files)
- [x] T-003 Rebase via graft (`commit-tree b10651f^{tree} -p de0bd8e` → `rebase --onto v4.14.2`); conflicts: account.rb (AccountSettingsSchema extraction), macro_policy.rb (tightened semantics merged w/ Overlay RBAC gate), Gemfile.lock (regen ruby:3.4 on VPS), ~84 enterprise/+workflows delete-vs-modify (git rm) — full log in runbooks/upstream-rebase-playbook.md
- [x] T-004 SC-001 verify: merge-base HEAD v4.14.2 == a946840 (tag commit) ✓; overlay-path diff vs backup-pre-r1 = empty ✓
- [x] T-005 Re-hook capacity routing — `Conversation#auto_assign_agent` DELETED upstream; new prepends V2CapacitySelection (AssignmentService#find_available_agent) + LegacyCapacitySelection (AgentAssignmentService#find_assignee) via initializer, zero upstream-file edits; detach-guard spec rewritten (commit e7f3bae). CI proof pending T-007.
- [x] T-006 License remediations (commit 2fb6818): audited.rb stray initializer deleted · rolify dropped + lock regen · auditLogs.js → overlay/audit_logs · dead routes (saml_settings, audit_logs outside overlay ns) removed. SC-007 greps = 0 ✓
- [x] T-007 CI green run 27326755788: 5,799 examples 0 failures 9 pending + policy/escalation gate 188/0 (SC-002/003); #14440 present (ffbf40c72, 0 overlay diff = SC-009). Triage trail: run 1 (27324704055) 448 fails = schema assume_migrated trap → schema.rb fork-owned; run 2 (27325852677) 367 = ConfigLoader db:migrate seeding + #9117 Blob.service leak → both fixed
- [x] T-008 Cherry-picks as 4 distinct commits (435ee9d #13536 · 25b13c9 #14214 · fefcfa1 #9117 · 65c4849 #13823); proven in green run 27326755788 (SC-008)
- [x] T-009 Mirror main promoted to a9649fa (force-with-lease vs b10651f; pre-R1 history on backup-pre-r1); playbook + STATUS.md + spec closed; ops pushed both remotes
