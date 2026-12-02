# Low-Level Design (LLD) & Operations Runbook — Chatwoot Public — Clean-Room MIT Helpdesk + Enterprise Overlay + AI Bot + Migration Suite

This document defines the module responsibilities, environment contract, and operational procedures for `chatwoot-public`.

## 1. Module and File Inventory

| Path | Responsibility |
|---|---|
| `OVERLAY.md & portable-overlay/` | Complete ADRs plus standalone portable `Overlay::` patch kit and `setup-upstream-fork.sh` |
| `app/controllers/api/v1/accounts/overlay/` | REST controllers for `audit_logs`, `custom_roles`, `sla_policies`, `business_hours_configs`, `saml_settings`, `capacity`, and `scheduled_rules` |
| `app/controllers/overlay/ & app/services/overlay/` | Hardened SAML 2.0 controllers, SLA `BusinessTimeCalculator`, `SlaListener`, capacity selector, and role manager |
| `spec/overlay/` | 160+ RSpec model, controller, policy, security, and `sla_dispatch_spec.rb` integration specs |
| `chatwoot-bot/` | Native FastAPI Chatwoot AgentBot (`src/webhook`, `src/chatwoot_client`, `src/domain`, `deploy/`, 161 pytests) |
| `migration-toolkit/freshworks-export/ & chatwoot-import/` | Ticket/contact/macro/rule exporters, E.164 transformers, and idempotent Chatwoot importer |
| `infra/self-host/ & tools/ci/` | Self-host Docker Compose + Nginx config and 10 feature-track specification & verification loops |
| `docs/migration-and-specs/` | Upstream rebase playbook, helpdesk migration playbook, clean-room licensing guide, and rollout specs |

## 2. Environment Variable Contract

| Variable | Default / Example | Required | Description |
|---|---|---|---|
| `FRONTEND_URL` | `https://support.example.org` | Yes | Public base URL of your self-hosted Chatwoot instance |
| `POSTGRES_HOST` | `postgres` | Yes | PostgreSQL 16+ host |
| `REDIS_URL` | `redis://redis:6379` | Yes | Redis URL for Sidekiq queues, ActionCable, and bot locks |
| `SECRET_KEY_BASE` | `openssl_rand_hex_64` | Yes | Rails secret key base for session and token signing |
| `OVERLAY_AUDIT_MAX_AUDITS_PER_RECORD` | `50` | Yes | Maximum retained audit snapshots per configuration record |
| `OVERLAY_SLA_CRON_MINUTES` | `5` | Yes | Evaluation interval for Sidekiq batch SLA breach detection |
| `OVERLAY_DEFAULT_AGENT_MAX_OPEN_CONVERSATIONS` | `25` | Yes | Default per-agent open conversation cap for capacity auto-assignment |

## 3. Extension Recipe

1. Copy `.env.example` to `.env`, set `FRONTEND_URL`, `SECRET_KEY_BASE`, `POSTGRES_*`, and `REDIS_URL`, and build locally with `docker compose -f docker-compose.production.yaml build`.
2. Run `rails db:chatwoot_prepare` and `rake overlay:seed_roles` to initialize the 14 `overlay_*` tables and 5 RBAC role presets.
3. Deploy `chatwoot-bot/` via `chatwoot-bot/deploy/docker-compose.yml` and register its `/webhook` URL as an AgentBot in Chatwoot.
4. If migrating from Freshdesk/Freshchat, populate `migration-toolkit/freshworks-export/.env` and `chatwoot-import/.env` and follow `docs/HELPDESK-MIGRATION-PLAYBOOK.md`.

## 4. Operations Runbook

### 1. Verify clean-room invariants, migration transforms, and all 161 chatwoot-bot tests

```bash
pytest -q tests_overlay/ migration-toolkit/freshworks-export/tests/ && PYTHONPATH=chatwoot-bot pytest -q chatwoot-bot/tests/
```

### 2. Seed the 5 default custom RBAC roles on a new account

```bash
bundle exec rake overlay:seed_roles
```

### 3. Run the full overlay RSpec suite inside Docker/Rails

```bash
bundle exec rspec spec/overlay
```

### 4. Export legacy helpdesk tickets/config & import into Chatwoot

```bash
python3 migration-toolkit/freshworks-export/run_full_export.py && python3 migration-toolkit/chatwoot-import/run_full_import.py
```
