# B-6: Freshchat Conversation History Archive

**status:** NOT-ARCHIVED  
**archive_verified:** false  
**evidence:** (s3 listing + row counts go here)  
**deadline_gate:** before playbook Week-8 decommission  

---

## What is B-6?

Task B-6 is the **one-time, irreversible export of all Freshchat conversation history to S3** before Self-Hosted Organization decommissions Freshworks (playbook Week 8). This archive serves as the permanent record of customer interactions prior to migration to Chatwoot.

## Why it's irreversible

- Once Freshworks is decommissioned, the Freshchat API becomes inaccessible
- No re-export is possible after that point
- Data loss = permanent loss of customer conversation history
- Recovery would require restoring from Freshworks backup (expensive, not guaranteed)

## The gate rule

**Freshworks decommission is FORBIDDEN until this file's `archive_verified:` field is true with evidence link.**

No exceptions. No honor-system reminders. No "we'll do it later."

A weekly reminder script (`~/.local/bin/chatwoot-b6-reminder.sh`) monitors this file every Monday at 10:00 AM. If `archive_verified: false`, a macOS notification fires and an ALERT file is written to `~/.local/state/chatwoot-b6-ALERT`. The decommission runbook will explicitly check for this ALERT file before allowing Week 8 to proceed.

## What the archive contains

- All Freshchat conversations from Self-Hosted Organization's account
- Full conversation history, metadata, attachments
- Row count and S3 listing as evidence
- Checksum / manifest for integrity verification

## Archive procedure (to be filled in during B-6 execution)

1. Run Freshworks export script (see `tools/freshworks-export/` + `docs/research/chatwoot-day1-export-map.md`)
2. Validate row counts against Freshchat API metadata
3. Upload to S3 bucket: `s3://NorthstarOps-archive/freshchat-history/`
4. Verify checksum and S3 listing
5. Update `evidence:` field below with S3 listing + row counts
6. Set `archive_verified: true`

## Evidence (to be filled on completion)

When archive is complete, provide:
- S3 object listing: `aws s3 ls s3://NorthstarOps-archive/freshchat-history/ --recursive`
- Conversation row count: `SELECT COUNT(*) FROM freshchat_conversations;`
- Message row count: `SELECT COUNT(*) FROM freshchat_messages;`
- Checksum: `sha256sum <export-file>`
- Completion timestamp

Example:
```
S3 Listing (2026-06-15 14:22 UTC):
s3://NorthstarOps-archive/freshchat-history/freshchat-conversations-2026-06-15.json.gz
s3://NorthstarOps-archive/freshchat-history/freshchat-messages-2026-06-15.json.gz
s3://NorthstarOps-archive/freshchat-history/manifest.json

Row counts (Freshworks DB, 2026-06-15 14:15 UTC):
conversations: 45,231
messages: 2,847,592

Checksum (SHA256):
freshchat-conversations-2026-06-15.json.gz: abc123def456...
freshchat-messages-2026-06-15.json.gz: xyz789abc123...
```

---

## Related runbooks

- `cutover-checklist.md` — Week 8 decommission gate references this file
- `rollback-plan.md` — archive serves as fallback for partial rollback scenarios
- `oncall-chatwoot.md` — new on-call will verify archive completed before taking Chatwoot to production
