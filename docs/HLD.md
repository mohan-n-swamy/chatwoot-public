# High-Level Design (HLD) — Chatwoot Public — Clean-Room MIT Helpdesk + Enterprise Overlay + AI Bot + Migration Suite

A unified, 100% MIT-licensed self-hosted Chatwoot Community Edition platform combining: (1) Chatwoot CE with the 6-track clean-room `Overlay::` governance pack (Audit Logs, 31-Permission Custom RBAC, Business-Hours SLA Engine, Hardened SAML 2.0 SSO, Agent Capacity Routing, Scheduled Rules), (2) a native FastAPI `chatwoot-bot/` AI AgentBot, (3) a full Helpdesk Migration Toolkit (`freshworks-export` + `chatwoot-import`), and (4) a standalone `portable-overlay/` rebase kit and self-host Nginx/Docker stack.

## 1. System Topology

```mermaid
flowchart TB
    Channels["WhatsApp · Email · Web Widget · API"] --> Rails["Chatwoot CE Rails Core (MIT)"]
    IdP["Okta / Entra / Google SAML 2.0"] --> Saml["Hardened Overlay::SamlCallbacksController"]
    Saml --> Rails
    Rails --> RBAC["Overlay::RolePermissions (31 Perms)"]
    Rails --> Audit["Audited::Audit (13 Config Models)"]
    Rails --> Cap["Overlay::CapacityAwareHandler"]
    Rails <-->|"AgentBot HMAC Webhook"| Bot["chatwoot-bot/ (FastAPI 7-Stage AI Bot)"]
    Sidekiq["Sidekiq Cron"] --> SLA["Overlay::Sla::EvaluateAppliedSlasJob"]
    Sidekiq --> Rules["Overlay::ScheduledRules::EvaluateService"]
    Migration["migration-toolkit/ (Export + Import)"] -->|"REST Upsert"| Rails
```

## 2. Architectural Decisions and Rejected Alternatives

| Decision | Why It Holds | Rejected Alternative |
|---|---|---|
| Combine app fork + migration-ops + AI bot + portable overlay into one repo | Gives self-hosters every piece needed to migrate, govern, automate, and rebase Chatwoot in one coherent codebase. | Splitting app, migration scripts, and bot across disconnected repos |
| Strip `enterprise/` at repository level instead of runtime flags | Guarantees `ChatwootApp.enterprise?` is structurally `false` and eliminates any legal ambiguity during Docker builds. | Pulling upstream `chatwoot/chatwoot` image and relying on feature flags |
| Isolate all custom code under `Overlay::` + keep `portable-overlay/` synced | Keeps upstream core modifications to <15 concern/listener lines so upstream security rebases stay fast. | Editing upstream controllers and models inline |
| Pre-computed SLA due timestamps + `AsyncDispatcher` listener registration | Ensures conversation/message events attach and pause SLAs in real time and Sidekiq batch sweeps detect breaches via indexed SQL. | Unwired unit-only SLA services or lazy UI checks |

## 3. Data Flow and Failure Boundaries

1. **Configuration Boundary:** Startup validates `.env` variables and declarative config schemas before accepting traffic or running scheduled jobs.
2. **Adapter Boundary:** External services (databases, chat channels, HRMS, warehouses, or LLM providers) sit behind explicit adapter modules so failures stay isolated and testable with local mocks.
3. **Observability and Audit:** State transitions and job executions emit structured logs and deterministic status records rather than mutating state silently.

## 4. Scaling Notes

- **1x to 10x load:** Single-node Docker Compose or process supervisor handles standard team workloads with indexed database queries and bounded worker concurrency.
- **First bottleneck at 10x+:** High-frequency webhook or batch ingestion queues; mitigate by separating the stateless HTTP receiver from background worker processes sharing Redis or PostgreSQL locks.
