# Chatwoot Public — Clean-Room MIT Helpdesk + Enterprise Overlay + AI Bot + Migration Suite

[![Start](https://github.com/mohan-n-swamy/chatwoot-public/actions/workflows/start.yml/badge.svg)](https://github.com/mohan-n-swamy/chatwoot-public/actions/workflows/start.yml)

A unified, 100% MIT-licensed self-hosted Chatwoot Community Edition platform combining: (1) Chatwoot CE with the 6-track clean-room `Overlay::` governance pack (Audit Logs, 31-Permission Custom RBAC, Business-Hours SLA Engine, Hardened SAML 2.0 SSO, Agent Capacity Routing, Scheduled Rules), (2) a native FastAPI `chatwoot-bot/` AI AgentBot, (3) a full Helpdesk Migration Toolkit (`freshworks-export` + `chatwoot-import`), and (4) a standalone `portable-overlay/` rebase kit and self-host Nginx/Docker stack.

![Chatwoot Public — Clean-Room MIT Helpdesk + Enterprise Overlay + AI Bot + Migration Suite Overview](docs/screens/overview.png)

![Workflow & Execution Surface](docs/screens/workflow.png)

## Why This Exists

Organizations outgrowing per-seat SaaS helpdesks (Freshchat, Freshdesk, Zendesk, Intercom) want to self-host Chatwoot under the MIT license, but need SAML SSO, custom roles, business-hours SLAs, agent capacity caps, audit logs, legacy ticket/config migration scripts, and a production AI webhook bot — with strict legal verification that zero proprietary `enterprise/` code exists in their image.

## Key Capabilities

- **Track A — Configuration Audit Log (`Overlay::AuditLogsController`):** Immutable JSONB before/after audit trail across 13 models excluding password/token fields.
- **Track B — 31-Permission Custom RBAC (`Overlay::CustomRole` & `Overlay::RolePermissions`):** PostgreSQL array permissions with 5 seed roles (`admin`, `agent`, `escalation_lead`, `billing_only`, `auditor`).
- **Track C — Business-Hours SLA Engine (`Overlay::Sla::*`):** `AsyncDispatcher`-wired `SlaListener` + Sidekiq cron batch breach evaluator (`frt_due_at`, `nrt_due_at`, `rt_due_at`) + outbound webhooks.
- **Track D — Hardened SAML 2.0 SSO (`Overlay::SamlSessionsController`):** Okta, Entra ID, and Google Workspace SSO via MIT `omniauth-saml` with `reset_session`, RelayState tenant guard, and Nokogiri `nonet` XXE defense.
- **Track E & F — Agent Capacity Routing & Scheduled Rules:** Per-agent/per-inbox `max_open_conversations` caps and cron-evaluated `Overlay::ScheduledRule` automations.
- **Bundled Native Chatwoot AI Bot (`chatwoot-bot/`):** Production FastAPI AgentBot with HMAC verification, Redis `SETNX` locks, PII `AUTH_GATE`, and 161 unit/integration tests.
- **Complete Migration Ops & Portable Rebase Kit (`migration-toolkit/`, `portable-overlay/`, `infra/self-host/`, `tools/ci/`):** Legacy ticket/config exporters, idempotent importer, standalone overlay patch tree, and 10 track specs.

## Quickstart

```bash
git clone https://github.com/mohan-n-swamy/chatwoot-public.git && cd chatwoot-public && make start
```

When it works, you see the overlay clean-room and migration exporter tests pass (`45 passed`) followed by the `chatwoot-bot` unit suite passing (`159 passed`, `26 skipped`) without loading the root Rails `.env`.

Prerequisites: Python 3.10+ (with `venv` and `pip`), `make`.

Next:
- Start PostgreSQL, Redis, Rails, and Sidekiq with the pinned container image (or build a local image first with `make docker`): `docker compose -f docker-compose.production.yaml up -d`
- Prepare the database and seed the overlay RBAC roles: `docker compose -f docker-compose.production.yaml exec rails bundle exec rails db:chatwoot_prepare && docker compose -f docker-compose.production.yaml exec rails bundle exec rake overlay:seed_roles`

## Configure for Your Organization

Set your inputs in `.env` (see `.env.example` for every option):

| Variable | Example | Purpose |
|---|---|---|
| `FRONTEND_URL` | `https://support.example.org` | Public base URL of your self-hosted Chatwoot instance |
| `POSTGRES_HOST` | `postgres` | PostgreSQL 16+ host |
| `REDIS_URL` | `redis://redis:6379` | Redis URL for Sidekiq queues, ActionCable, and bot locks |
| `SECRET_KEY_BASE` | `openssl_rand_hex_64` | Rails secret key base for session and token signing |
| `OVERLAY_AUDIT_MAX_AUDITS_PER_RECORD` | `50` | Maximum retained audit snapshots per configuration record |
| `OVERLAY_SLA_CRON_MINUTES` | `5` | Evaluation interval for Sidekiq batch SLA breach detection |
| `OVERLAY_DEFAULT_AGENT_MAX_OPEN_CONVERSATIONS` | `25` | Default per-agent open conversation cap for capacity auto-assignment |

## Adaptation Steps

1. Copy `.env.example` to `.env`, set `FRONTEND_URL`, `SECRET_KEY_BASE`, `POSTGRES_*`, and `REDIS_URL`, and build locally with `docker compose -f docker-compose.production.yaml build`.
2. Run `rails db:chatwoot_prepare` and `rake overlay:seed_roles` to initialize the 14 `overlay_*` tables and 5 RBAC role presets.
3. Deploy `chatwoot-bot/` via `chatwoot-bot/deploy/docker-compose.yml` and register its `/webhook` URL as an AgentBot in Chatwoot.
4. If migrating from Freshdesk/Freshchat, populate `migration-toolkit/freshworks-export/.env` and `chatwoot-import/.env` and follow `docs/HELPDESK-MIGRATION-PLAYBOOK.md`.

## Documentation & AI Agent Web Discovery

- **Live Web & AI Index Page:** `https://mohan-n-swamy.github.io/repos/chatwoot-public/`
- **[AI-README.md](AI-README.md)** — Machine-readable capabilities, required inputs, and adaptation playbook for Claude Code, Codex, Cursor, and AI agents.
- **[llms.txt](llms.txt)** & **[llms-full.txt](llms-full.txt)** — `llmstxt.org` structured index and single-file complete specification corpus for instant LLM ingestion.
- **[ai-manifest.json](ai-manifest.json)** & **[.well-known/agent.json](.well-known/agent.json)** — Schema.org `SoftwareSourceCode` & Agent Card JSON metadata for web/AI indexers.
- **[AGENTS.md](AGENTS.md)** — Repository commands and invariants for coding agents.
- **[Product Requirements (PRD)](docs/PRD.md)** — Personas, jobs-to-be-done, inputs, and phasing.
- **[Working-Backwards PR-FAQ](docs/PR-FAQ.md)** — Press release, adopter FAQ, and engineering FAQ.
- **[High-Level Design (HLD)](docs/HLD.md)** — Mermaid architecture diagram, decisions, and scaling boundaries.
- **[Low-Level Design & Runbook (LLD)](docs/LLD.md)** — Module map, `.env` contract, and operational runbook.
- **[2026 Research & Landscape Notes](docs/RESEARCH-2026.md)** — Ecosystem comparison, standards alignment, and modernization decisions.

## Search Keywords

`chatwoot`, `self-hosted`, `customer-support`, `helpdesk`, `sla-management`, `rbac`, `audit-log`, `saml-sso`, `whatsapp`, `omnichannel`, `ruby-on-rails`, `open-source`

## License

MIT — see [LICENSE](LICENSE).
