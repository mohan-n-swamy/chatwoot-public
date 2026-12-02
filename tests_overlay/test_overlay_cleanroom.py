"""Automated verification suite for Unified Chatwoot Public (Clean-Room Overlay + Migration Ops + Chatwoot AI Bot + Portable Overlay)."""
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]


class CleanRoomOverlayTests(unittest.TestCase):
    def test_enterprise_directory_is_absent(self):
        self.assertFalse((REPO / "enterprise").exists(), "Proprietary enterprise/ directory must not exist")

    def test_unused_rolify_removed_and_audited_present(self):
        gemfile = (REPO / "Gemfile").read_text(encoding="utf-8")
        self.assertIn("gem 'audited'", gemfile)
        self.assertIn("omniauth-saml", gemfile)
        self.assertNotIn("rolify", gemfile)
        self.assertFalse((REPO / "config" / "initializers" / "audited.rb").exists())
        self.assertTrue((REPO / "config" / "initializers" / "overlay_audited.rb").is_file())

    def test_all_six_overlay_tracks_and_combined_migration_ops_exist(self):
        expected_files = [
            "app/controllers/api/v1/accounts/overlay/audit_logs_controller.rb",
            "app/models/overlay/custom_role.rb",
            "app/models/concerns/overlay/role_permissions.rb",
            "app/models/overlay/sla_policy.rb",
            "app/services/overlay/sla/business_time_calculator.rb",
            "app/services/overlay/sla/evaluate_applied_slas_service.rb",
            "app/controllers/overlay/saml_sessions_controller.rb",
            "app/controllers/overlay/saml_callbacks_controller.rb",
            "app/services/overlay/auto_assignment/capacity_aware_handler.rb",
            "app/models/overlay/scheduled_rule.rb",
            "app/javascript/dashboard/api/auditLogs.js",
            "spec/overlay/integration/sla_dispatch_spec.rb",
            "migration-toolkit/freshworks-export/run_full_export.py",
            "migration-toolkit/freshworks-export/export_tickets.py",
            "migration-toolkit/chatwoot-import/run_full_import.py",
            "chatwoot-bot/src/webhook/handler.py",
            "chatwoot-bot/src/chatwoot_client/client.py",
            "portable-overlay/OVERLAY.md",
            "portable-overlay/setup-upstream-fork.sh",
            "infra/self-host/docker-compose.chatwoot.yml",
            "tools/ci/specs/sla-engine.md",
            "docs/UPSTREAM-REBASE-PLAYBOOK.md",
            "docs/HELPDESK-MIGRATION-PLAYBOOK.md",
        ]
        for rel in expected_files:
            p = REPO / rel
            self.assertTrue(p.is_file(), f"Missing expected unified Chatwoot file: {rel}")

    def test_saml_hardening_and_sla_dispatcher_wired(self):
        saml_cb = (REPO / "app" / "controllers" / "overlay" / "saml_callbacks_controller.rb").read_text(encoding="utf-8")
        self.assertIn("reset_session", saml_cb)
        async_disp = (REPO / "app" / "dispatchers" / "async_dispatcher.rb").read_text(encoding="utf-8")
        self.assertIn("Overlay::SlaListener", async_disp)

    def test_zero_enterprise_or_legacy_namespace_in_overlay_and_portable_kit(self):
        overlay_roots = [
            REPO / "app" / "models" / "overlay",
            REPO / "app" / "services" / "overlay",
            REPO / "app" / "controllers" / "overlay",
            REPO / "app" / "controllers" / "api" / "v1" / "accounts" / "overlay",
            REPO / "app" / "policies" / "overlay",
            REPO / "portable-overlay" / "app",
        ]
        for root in overlay_roots:
            if not root.exists():
                continue
            for rb in root.rglob("*.rb"):
                txt = rb.read_text(encoding="utf-8")
                self.assertNotIn("Enterprise::", txt)

    def test_routes_mount_overlay_namespace(self):
        routes = (REPO / "config" / "routes.rb").read_text(encoding="utf-8")
        self.assertIn("namespace :overlay", routes)
        audit_js = (REPO / "app" / "javascript" / "dashboard" / "api" / "auditLogs.js").read_text(encoding="utf-8")
        self.assertIn("overlay/audit_logs", audit_js)


if __name__ == "__main__":
    unittest.main()
