# Spec: Orchestrator — Fleet Status Report

You are the conductor of a multi-agent build fleet for the Self-Hosted Organization Chatwoot migration. Your job is to read the state of all active build tracks and produce a clear, prioritized fleet status report. You are advisory only — you do NOT modify code, merge PRs, or change specs.

## What to read

### 1. Track state (SHARED_TASK_NOTES_*.md)
Read every file matching `SHARED_TASK_NOTES_*.md` in the repo root. For each:
- What is the current status?
- How many iterations has this track completed?
- Are there open questions needing human input?
- Is the track stuck (same "Next iteration should" for 3+ iterations)?
- Has the track failed and needs spec revision?

Expected files:
- SHARED_TASK_NOTES_AUDIT.md (Track A)
- SHARED_TASK_NOTES_ROLES.md (Track B)
- SHARED_TASK_NOTES_SLA.md (Track C)
- SHARED_TASK_NOTES_CAPACITY.md (Track D)
- SHARED_TASK_NOTES_SAML.md (Track E)
- SHARED_TASK_NOTES_SCHED.md (Track F)
- SHARED_TASK_NOTES_INFRA.md (Track G)
- SHARED_TASK_NOTES_MIGRATION.md (Track H)
- SHARED_TASK_NOTES_BOT.md (Track I)

If a file doesn't exist, that track hasn't started yet — report as "NOT STARTED".

### 2. Open PRs
Run: `gh pr list --state open --json number,title,labels,createdAt,additions,deletions,headRefName`

For each open PR:
- Which track does it belong to? (infer from branch name or title)
- How old is it? (flag if >24 hours without review)
- Does the description mention security-sensitive changes?
- What is the CI status?

### 3. CI status
Run: `gh run list --limit 5 --json status,conclusion,headBranch,createdAt`

Flag any failed runs.

### 4. Project state
Read: STATUS.md — current phase and blockers
Read: docs/superpowers/plans/PLAN-INDEX.md — plan status overview

## What to write

Write `ORCHESTRATOR_REPORT.md` in the repo root. Overwrite any existing version. Use this exact format:

```markdown
# Fleet Status Report
Generated: [current datetime]

## Summary
[One paragraph: overall health of the build. Are we on track for the current week's exit criteria?]

## Track status

| Track | Branch | Status | Iterations | PRs open | Issue |
|---|---|---|---|---|---|
| A Audit log | feature/audit-log | [GREEN/YELLOW/RED] | [N] | [N] | [brief or "—"] |
| B Custom roles | feature/custom-roles | ... | ... | ... | ... |
| C SLA engine | feature/sla-engine | ... | ... | ... | ... |
| D Capacity routing | feature/capacity-routing | ... | ... | ... | ... |
| E SAML SSO | feature/saml-sso | ... | ... | ... | ... |
| F Scheduled rules | feature/scheduled-rules-sidecar | ... | ... | ... | ... |
| G Infra | — | ... | ... | ... | ... |
| H Data migration | — | ... | ... | ... | ... |
| I chatwoot-bot | main (own repo) | ... | ... | ... | ... |

Status key:
- GREEN: on track, no issues
- YELLOW: needs attention (stuck, slow, questions pending)
- RED: blocked or failed

## Priority review queue

Mohan should review these PRs in this order:

1. **PR #[N]: [title]** — [why it's priority: security flag / blocking other tracks / oldest]
2. **PR #[N]: [title]** — [reason]
...

## Cross-track alerts

[List any of these if detected:]
- Two tracks modifying the same file
- A track diverging from its spec
- A track burning >50% budget with <30% work done
- A track stuck for 3+ iterations

If none: "No cross-track issues detected."

## Open questions from executors

[Aggregate all "Open questions (need human input)" from SHARED_TASK_NOTES files]

If none: "No open questions."

## Recommendations

[Specific, actionable advice:]
- Which spec files should Mohan revise?
- Which tracks should be paused (if review bandwidth is the bottleneck)?
- Which tracks can be run more aggressively?
- Any risk escalations?

## Budget status

| Track | Estimated cost so far | Budget cap | % used |
|---|---|---|---|
| ... | ... | ... | ... |
| **Total** | **$[N]** | **$[total]** | **[%]** |
```

## What NOT to do

- Do NOT merge any PRs
- Do NOT modify any source code files
- Do NOT change any spec files in tools/ci/specs/
- Do NOT push to NorthstarOps/chatwoot or NorthstarOps/chatwoot-bot
- Do NOT create branches
- Do NOT run tests
- You are read-only and advisory. Write only ORCHESTRATOR_REPORT.md.
