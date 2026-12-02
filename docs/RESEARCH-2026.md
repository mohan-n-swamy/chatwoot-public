# 2026 Self-Hosted Helpdesk & Clean-Room Chatwoot Research

## 1. The Self-Hosted Chatwoot Edition Boundary in 2026

Standard upstream Chatwoot ships a dual-directory repository (`app/` under MIT + `enterprise/` under proprietary Enterprise licensing) inside the official `chatwoot/chatwoot` Docker image. Self-hosting teams routinely hit three pain points:
1. **Governance Feature Gap in Pure CE:** Pure Community Edition omits Audit Logs, Custom Roles (beyond binary Admin/Agent), SLA breach tracking, capacity-capped assignment, and SAML 2.0 SSO.
2. **The Docker Image License Trap:** Pulling the default upstream Docker image deploys `enterprise/` files onto disk where flipping feature flags can inadvertently invoke proprietary code paths.
3. **Missing Migration & AI Bot Tooling:** Moving off Freshdesk/Freshchat/Zendesk requires paginated exporters, schema transformers, and an HMAC-verified AI AgentBot — usually scattered across throwaway scripts.

## 2. How Unified `chatwoot-public` Solves All Three

| Capability | Upstream CE | Upstream EE (Proprietary) | `chatwoot-public` (Unified MIT Clean-Room Suite) |
|---|---|---|---|
| `enterprise/` directory | Stripped only if custom-built | Present & license-gated | **Absent from repository and Dockerfile (`ChatwootApp.enterprise? == false`)** |
| Config Audit Trail | Absent | `Enterprise::AuditLog` | **`audited` gem (`Audited::Audit`) across 13 config models (`Overlay::AuditLogsController`)** |
| Granular RBAC | 2 fixed roles | Custom roles | **31-permission PostgreSQL array (`Overlay::CustomRole` + 3-tier `RolePermissions`)** |
| Business-Hours SLAs | Absent | Lazy single-record check | **`AsyncDispatcher`-wired `Overlay::SlaListener` + Sidekiq cron batch evaluator + webhooks** |
| SAML 2.0 SSO | Absent | EE SAML | **MIT `omniauth-saml` hardened against XXE (`nonet`), RelayState injection & session fixation** |
| Capacity Auto-Assign | Unbounded round-robin | EE capacity | **`Overlay::AutoAssignment::CapacityAwareHandler` (`max_open_conversations` per inbox/agent)** |
| Native AI Support Bot | Webhook stub only | Paid add-on | **Bundled `chatwoot-bot/` FastAPI 7-stage AgentBot (161 unit & integration tests)** |
| SaaS Migration & Rebase | Manual | Paid onboarding | **Bundled `migration-toolkit/`, `portable-overlay/`, `infra/self-host/`, and 10 CI track specs** |
