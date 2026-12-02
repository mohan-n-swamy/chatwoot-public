# Product Requirements Document — Chatwoot Public — Clean-Room MIT Helpdesk + Enterprise Overlay + AI Bot + Migration Suite

A unified, 100% MIT-licensed self-hosted Chatwoot Community Edition platform combining: (1) Chatwoot CE with the 6-track clean-room `Overlay::` governance pack (Audit Logs, 31-Permission Custom RBAC, Business-Hours SLA Engine, Hardened SAML 2.0 SSO, Agent Capacity Routing, Scheduled Rules), (2) a native FastAPI `chatwoot-bot/` AI AgentBot, (3) a full Helpdesk Migration Toolkit (`freshworks-export` + `chatwoot-import`), and (4) a standalone `portable-overlay/` rebase kit and self-host Nginx/Docker stack.

## 1. Problem

Organizations outgrowing per-seat SaaS helpdesks (Freshchat, Freshdesk, Zendesk, Intercom) want to self-host Chatwoot under the MIT license, but need SAML SSO, custom roles, business-hours SLAs, agent capacity caps, audit logs, legacy ticket/config migration scripts, and a production AI webhook bot — with strict legal verification that zero proprietary `enterprise/` code exists in their image.

## 2. Users and Jobs-to-be-Done

| Persona | Job-to-be-Done |
|---|---|
| VP Engineering / Support Ops Lead | Replace $50K-$250K/yr per-seat SaaS helpdesk spend with a complete self-hosted omnichannel inbox, AI triage bot, SAML SSO, SLAs, custom RBAC, and audit logs. |
| Security & Legal Compliance Reviewer | Verify deterministically that `enterprise/` is absent and every governance module (`Overlay::*`) uses MIT gems (`audited`, `omniauth-saml`) hardened against XXE and session fixation. |
| Migration & Platform Engineer | Export tickets, contacts, groups, macros, and rules from Freshworks, import idempotently into Chatwoot, deploy via `infra/self-host/`, and rebase cleanly on future upstream releases using `portable-overlay/`. |

## 3. Core Capabilities

- **Track A — Configuration Audit Log (`Overlay::AuditLogsController`):** Immutable JSONB before/after audit trail across 13 models excluding password/token fields.
- **Track B — 31-Permission Custom RBAC (`Overlay::CustomRole` & `Overlay::RolePermissions`):** PostgreSQL array permissions with 5 seed roles (`admin`, `agent`, `escalation_lead`, `billing_only`, `auditor`).
- **Track C — Business-Hours SLA Engine (`Overlay::Sla::*`):** `AsyncDispatcher`-wired `SlaListener` + Sidekiq cron batch breach evaluator (`frt_due_at`, `nrt_due_at`, `rt_due_at`) + outbound webhooks.
- **Track D — Hardened SAML 2.0 SSO (`Overlay::SamlSessionsController`):** Okta, Entra ID, and Google Workspace SSO via MIT `omniauth-saml` with `reset_session`, RelayState tenant guard, and Nokogiri `nonet` XXE defense.
- **Track E & F — Agent Capacity Routing & Scheduled Rules:** Per-agent/per-inbox `max_open_conversations` caps and cron-evaluated `Overlay::ScheduledRule` automations.
- **Bundled Native Chatwoot AI Bot (`chatwoot-bot/`):** Production FastAPI AgentBot with HMAC verification, Redis `SETNX` locks, PII `AUTH_GATE`, and 161 unit/integration tests.
- **Complete Migration Ops & Portable Rebase Kit (`migration-toolkit/`, `portable-overlay/`, `infra/self-host/`, `tools/ci/`):** Legacy ticket/config exporters, idempotent importer, standalone overlay patch tree, and 10 track specs.

## 4. Configurable Inputs

Adopters configure the system for their own organization without editing core application logic:

| Variable | Default / Example | Purpose |
|---|---|---|
| `FRONTEND_URL` | `https://support.example.org` | Public base URL of your self-hosted Chatwoot instance |
| `POSTGRES_HOST` | `postgres` | PostgreSQL 16+ host |
| `REDIS_URL` | `redis://redis:6379` | Redis URL for Sidekiq queues, ActionCable, and bot locks |
| `SECRET_KEY_BASE` | `openssl_rand_hex_64` | Rails secret key base for session and token signing |
| `OVERLAY_AUDIT_MAX_AUDITS_PER_RECORD` | `50` | Maximum retained audit snapshots per configuration record |
| `OVERLAY_SLA_CRON_MINUTES` | `5` | Evaluation interval for Sidekiq batch SLA breach detection |
| `OVERLAY_DEFAULT_AGENT_MAX_OPEN_CONVERSATIONS` | `25` | Default per-agent open conversation cap for capacity auto-assignment |

## 5. Phasing and Stability Exit Criteria

1. **Phase 1 (Local Synthetic Run):** Clone the repository, copy `.env.example` to `.env`, and run the quickstart commands against synthetic seed data. Exit criterion: smoke checks pass with zero external credentials.
2. **Phase 2 (Read-Only Shadow Wiring):** Connect read-only credentials or webhook listeners in shadow/dry-run mode. Exit criterion: 100 consecutive events or queries reconcile cleanly against source records.
3. **Phase 3 (Production Cutover):** Enable live writes, alerts, or routing behind bounded retry and idempotency guards.

## 6. Non-Goals

- Shipping organization-specific business rules hardcoded in application source.
- Storing credentials, personal customer records, or tenant URLs inside version control.
- Replacing deterministic validation or arithmetic with unconstrained model prompts.
