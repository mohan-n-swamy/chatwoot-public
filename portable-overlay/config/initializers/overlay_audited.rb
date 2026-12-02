# frozen_string_literal: true

# === COMMUNITY OVERLAY: Audit Log ===
# Configures the `audited` gem for the Self-Hosted Organization audit trail.
# The gem's `Audited::Audit` model is used directly -- no custom model needed.
# Per-model auditing is configured via `audited` macros in each model file.

Audited.config do |config|
  config.audit_class = Audited::Audit
  config.max_audits = 50 # per record, prevent unbounded growth
end
