# AGENTS.md — Chatwoot Public — Clean-Room MIT Helpdesk + Enterprise Overlay + AI Bot + Migration Suite

Read this file first before modifying `chatwoot-public`.

## Purpose

A unified, 100% MIT-licensed self-hosted Chatwoot Community Edition platform combining: (1) Chatwoot CE with the 6-track clean-room `Overlay::` governance pack (Audit Logs, 31-Permission Custom RBAC, Business-Hours SLA Engine, Hardened SAML 2.0 SSO, Agent Capacity Routing, Scheduled Rules), (2) a native FastAPI `chatwoot-bot/` AI AgentBot, (3) a full Helpdesk Migration Toolkit (`freshworks-export` + `chatwoot-import`), and (4) a standalone `portable-overlay/` rebase kit and self-host Nginx/Docker stack.

## Commands

```bash
docker compose -f docker-compose.production.yaml build   # builds locally from clean-room MIT tree (zero enterprise/)
docker compose -f docker-compose.production.yaml up -d
docker compose -f docker-compose.production.yaml exec rails bundle exec rails db:chatwoot_prepare
docker compose -f docker-compose.production.yaml exec rails bundle exec rake overlay:seed_roles
pytest -q tests_overlay/ migration-toolkit/freshworks-export/tests/ && PYTHONPATH=chatwoot-bot pytest -q chatwoot-bot/tests/
```

## Module Map

  - `OVERLAY.md & portable-overlay/`: Complete ADRs plus standalone portable `Overlay::` patch kit and `setup-upstream-fork.sh`
  - `app/controllers/api/v1/accounts/overlay/`: REST controllers for `audit_logs`, `custom_roles`, `sla_policies`, `business_hours_configs`, `saml_settings`, `capacity`, and `scheduled_rules`
  - `app/controllers/overlay/ & app/services/overlay/`: Hardened SAML 2.0 controllers, SLA `BusinessTimeCalculator`, `SlaListener`, capacity selector, and role manager
  - `spec/overlay/`: 160+ RSpec model, controller, policy, security, and `sla_dispatch_spec.rb` integration specs
  - `chatwoot-bot/`: Native FastAPI Chatwoot AgentBot (`src/webhook`, `src/chatwoot_client`, `src/domain`, `deploy/`, 161 pytests)
  - `migration-toolkit/freshworks-export/ & chatwoot-import/`: Ticket/contact/macro/rule exporters, E.164 transformers, and idempotent Chatwoot importer
  - `infra/self-host/ & tools/ci/`: Self-host Docker Compose + Nginx config and 10 feature-track specification & verification loops
  - `docs/migration-and-specs/`: Upstream rebase playbook, helpdesk migration playbook, clean-room licensing guide, and rollout specs

## Invariants

1. Keep all organization names, credentials, domains, and thresholds in `.env` or external config files. Never hardcode company names, host IPs, or secrets in source files.
2. Deterministic business logic belongs in code and lookup tables, not inside LLM prompts.
3. Update `docs/HLD.md`, `docs/LLD.md`, and `.env.example` in the same commit whenever an interface or environment variable changes.
4. Run the repository smoke check and secret scan before opening a pull request.
