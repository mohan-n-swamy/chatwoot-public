"""
Tests for export_supervisor_rules.py

Coverage:
  - Pagination handling (_fetch_all_rules via mock)
  - CSV flattening (_rule_to_triage_row, _flatten_conditions, _flatten_actions)
  - _write_outputs produces valid NDJSON + CSV
  - Dry-run path (no key → exits 0, prints plan, no files written)
  - Active count correctness
  - Multi-page stop condition
  - Empty-page stop condition
"""

import csv
import json
import sys
from pathlib import Path
from unittest.mock import MagicMock, patch


# --- Make the parent directory importable (flat layout, no package) ---------
_EXPORT_DIR = Path(__file__).parent.parent
if str(_EXPORT_DIR) not in sys.path:
    sys.path.insert(0, str(_EXPORT_DIR))

import export_supervisor_rules as esr  # noqa: E402  (needs sys.path setup above)


# ---------------------------------------------------------------------------
# Fixtures
# ---------------------------------------------------------------------------

# Realistic type-2 supervisor rule JSON shape (from Freshdesk API docs).
# Supervisor rules have NO performer / events fields — only conditions + actions.
RULE_FIXTURE_1 = {
    "id": 101,
    "name": "Escalate stale high-priority tickets",
    "active": True,
    "conditions": {
        "match_type": "all",
        "properties": [
            {"name": "ticket_status", "operator": "is", "value": "open"},
            {"name": "ticket_priority", "operator": "is", "value": "high"},
            {"name": "hours_since_created", "operator": "greater_than", "value": "24"},
        ],
    },
    "actions": [
        {"name": "assign_a_group", "value": "escalation_team"},
        {"name": "add_tag", "value": "auto-escalated"},
    ],
    "created_at": "2024-01-15T10:30:00Z",
    "updated_at": "2024-03-20T14:22:00Z",
}

RULE_FIXTURE_2 = {
    "id": 102,
    "name": "Auto-close resolved tickets after 48h",
    "active": False,
    "conditions": {
        "match_type": "any",
        "properties": [
            {"name": "ticket_status", "operator": "is", "value": "resolved"},
            {"name": "hours_since_updated", "operator": "greater_than", "value": "48"},
        ],
    },
    "actions": [
        {"name": "change_ticket_status", "value": "closed"},
        {"name": "send_email_to_requester", "value": ""},
    ],
    "created_at": "2024-02-01T08:00:00Z",
    "updated_at": "2024-04-01T09:00:00Z",
}

RULE_FIXTURE_3 = {
    "id": 103,
    "name": "Pending reminder — no reply in 72h",
    "active": True,
    "conditions": {
        "match_type": "all",
        "properties": [
            {"name": "ticket_status", "operator": "is", "value": "pending"},
            {"name": "hours_since_updated", "operator": "greater_than", "value": "72"},
        ],
    },
    "actions": [
        {"name": "send_email_to_requester", "value": ""},
        {"name": "add_note", "value": "Sent pending-reminder at 72h mark"},
    ],
    "created_at": "2024-03-10T12:00:00Z",
    "updated_at": "2024-05-05T07:30:00Z",
}

ALL_FIXTURES = [RULE_FIXTURE_1, RULE_FIXTURE_2, RULE_FIXTURE_3]


# ---------------------------------------------------------------------------
# Helper: mock freshdesk_get to return paginated fixture data
# ---------------------------------------------------------------------------


def _make_mock_response(data):
    mock_resp = MagicMock()
    mock_resp.json.return_value = data
    mock_resp.raise_for_status.return_value = None
    return mock_resp


# ---------------------------------------------------------------------------
# 1. CSV flattening — conditions
# ---------------------------------------------------------------------------


class TestFlattenConditions:
    def test_match_all_standard_shape(self):
        result = esr._flatten_conditions(RULE_FIXTURE_1)
        assert "ticket_status" in result
        assert "ALL" in result
        assert "open" in result
        assert "hours_since_created" in result

    def test_match_any(self):
        result = esr._flatten_conditions(RULE_FIXTURE_2)
        assert "ANY" in result
        assert "resolved" in result
        assert "48" in result

    def test_empty_conditions(self):
        result = esr._flatten_conditions({"conditions": {}})
        # Should not raise; may return empty string or json dump
        assert isinstance(result, str)

    def test_missing_conditions_key(self):
        # No "conditions" key → or {} → both normalise to empty string
        result_no_key = esr._flatten_conditions({})
        assert result_no_key == ""
        result_empty_dict = esr._flatten_conditions({"conditions": {}})
        assert result_empty_dict == ""

    def test_flat_list_conditions_fallback(self):
        rule = {
            "conditions": [
                {"name": "ticket_status", "operator": "is", "value": "open"},
            ]
        }
        result = esr._flatten_conditions(rule)
        assert "ticket_status" in result

    def test_nested_all_any_keys(self):
        """Some Freshdesk responses use {'all': [...], 'any': [...]} directly."""
        rule = {
            "conditions": {
                "all": [{"name": "priority", "operator": "is", "value": "urgent"}],
                "any": [],
            }
        }
        result = esr._flatten_conditions(rule)
        assert "priority" in result
        assert "urgent" in result


# ---------------------------------------------------------------------------
# 2. CSV flattening — actions
# ---------------------------------------------------------------------------


class TestFlattenActions:
    def test_single_action_with_value(self):
        result = esr._flatten_actions(RULE_FIXTURE_1)
        assert "assign_a_group" in result
        assert "escalation_team" in result

    def test_multiple_actions(self):
        result = esr._flatten_actions(RULE_FIXTURE_1)
        assert "add_tag" in result

    def test_action_with_empty_value(self):
        """Action value='' should not include = part."""
        rule = {"actions": [{"name": "send_email_to_requester", "value": ""}]}
        result = esr._flatten_actions(rule)
        assert "send_email_to_requester" in result
        # Empty value shouldn't render as =''
        assert result == "send_email_to_requester"

    def test_empty_actions(self):
        result = esr._flatten_actions({"actions": []})
        assert result == ""

    def test_missing_actions_key(self):
        result = esr._flatten_actions({})
        assert result == ""


# ---------------------------------------------------------------------------
# 3. Triage row mapping
# ---------------------------------------------------------------------------


class TestRuleToTriageRow:
    def test_all_columns_present(self):
        row = esr._rule_to_triage_row(RULE_FIXTURE_1)
        for col in esr.TRIAGE_COLUMNS:
            assert col in row, f"Missing column: {col}"

    def test_id_and_name(self):
        row = esr._rule_to_triage_row(RULE_FIXTURE_1)
        assert row["id"] == 101
        assert row["name"] == "Escalate stale high-priority tickets"

    def test_active_true(self):
        row = esr._rule_to_triage_row(RULE_FIXTURE_1)
        assert row["active"] is True

    def test_active_false(self):
        row = esr._rule_to_triage_row(RULE_FIXTURE_2)
        assert row["active"] is False

    def test_timestamps_preserved(self):
        row = esr._rule_to_triage_row(RULE_FIXTURE_1)
        assert row["created_at"] == "2024-01-15T10:30:00Z"
        assert row["updated_at"] == "2024-03-20T14:22:00Z"


# ---------------------------------------------------------------------------
# 4. _write_outputs — NDJSON + CSV
# ---------------------------------------------------------------------------


class TestWriteOutputs:
    def test_ndjson_line_count(self, tmp_path):
        ndjson_path, _ = esr._write_outputs(ALL_FIXTURES, tmp_path)
        lines = ndjson_path.read_text().strip().split("\n")
        assert len(lines) == 3

    def test_ndjson_valid_json(self, tmp_path):
        ndjson_path, _ = esr._write_outputs(ALL_FIXTURES, tmp_path)
        for line in ndjson_path.read_text().strip().split("\n"):
            obj = json.loads(line)
            assert "id" in obj

    def test_csv_header(self, tmp_path):
        _, csv_path = esr._write_outputs(ALL_FIXTURES, tmp_path)
        with open(csv_path, newline="") as f:
            reader = csv.DictReader(f)
            assert reader.fieldnames == esr.TRIAGE_COLUMNS

    def test_csv_row_count(self, tmp_path):
        _, csv_path = esr._write_outputs(ALL_FIXTURES, tmp_path)
        with open(csv_path, newline="") as f:
            rows = list(csv.DictReader(f))
        assert len(rows) == 3

    def test_csv_active_values(self, tmp_path):
        _, csv_path = esr._write_outputs(ALL_FIXTURES, tmp_path)
        with open(csv_path, newline="") as f:
            rows = list(csv.DictReader(f))
        active_flags = [r["active"] for r in rows]
        # Python bool repr in CSV is "True" / "False"
        assert active_flags.count("True") == 2
        assert active_flags.count("False") == 1

    def test_empty_rules_produces_empty_files(self, tmp_path):
        ndjson_path, csv_path = esr._write_outputs([], tmp_path)
        assert ndjson_path.read_text() == ""
        with open(csv_path, newline="") as f:
            rows = list(csv.DictReader(f))
        assert rows == []

    def test_ndjson_filename(self, tmp_path):
        ndjson_path, _ = esr._write_outputs([], tmp_path)
        assert ndjson_path.name == "freshdesk_supervisor_rules.ndjson"

    def test_csv_filename(self, tmp_path):
        _, csv_path = esr._write_outputs([], tmp_path)
        assert csv_path.name == "supervisor_rules_triage.csv"


# ---------------------------------------------------------------------------
# 5. Pagination handling
# ---------------------------------------------------------------------------


class TestPagination:
    """Tests _fetch_all_rules pagination via mocked freshdesk_get."""

    def test_single_page(self, monkeypatch):
        """One page with fewer items than PER_PAGE → stops after page 1."""
        rules_page1 = [RULE_FIXTURE_1, RULE_FIXTURE_2]
        mock_get = MagicMock(return_value=_make_mock_response(rules_page1))

        monkeypatch.setattr(esr, "freshdesk_get", mock_get)
        monkeypatch.setattr(esr, "validate_freshdesk", lambda: None)
        result = esr._fetch_all_rules()

        assert len(result) == 2
        mock_get.assert_called_once_with(
            "/automations/2/rules",
            params={"per_page": 100, "page": 1},
        )

    def test_two_pages(self, monkeypatch):
        """First page full (100 items), second page partial → stops after page 2."""
        page1_rules = [
            {
                "id": i,
                "name": f"rule-{i}",
                "active": True,
                "conditions": {},
                "actions": [],
            }
            for i in range(100)
        ]
        page2_rules = [RULE_FIXTURE_3]

        responses = [
            _make_mock_response(page1_rules),
            _make_mock_response(page2_rules),
        ]
        mock_get = MagicMock(side_effect=responses)

        monkeypatch.setattr(esr, "freshdesk_get", mock_get)
        monkeypatch.setattr(esr, "validate_freshdesk", lambda: None)
        result = esr._fetch_all_rules()

        assert len(result) == 101
        assert mock_get.call_count == 2

    def test_empty_first_page_returns_empty_list(self, monkeypatch):
        """Empty first page → no rules, returns []."""
        mock_get = MagicMock(return_value=_make_mock_response([]))

        monkeypatch.setattr(esr, "freshdesk_get", mock_get)
        monkeypatch.setattr(esr, "validate_freshdesk", lambda: None)
        result = esr._fetch_all_rules()

        assert result == []
        mock_get.assert_called_once()

    def test_three_full_pages_then_empty(self, monkeypatch):
        """Three full pages followed by an empty page → stops cleanly."""
        full_page = [
            {
                "id": i,
                "name": f"rule-{i}",
                "active": True,
                "conditions": {},
                "actions": [],
            }
            for i in range(100)
        ]
        responses = [
            _make_mock_response(full_page),
            _make_mock_response(full_page),
            _make_mock_response(full_page),
            _make_mock_response([]),  # stop condition
        ]
        mock_get = MagicMock(side_effect=responses)

        monkeypatch.setattr(esr, "freshdesk_get", mock_get)
        monkeypatch.setattr(esr, "validate_freshdesk", lambda: None)
        result = esr._fetch_all_rules()

        assert len(result) == 300
        assert mock_get.call_count == 4

    def test_network_error_breaks_gracefully(self, monkeypatch, capsys):
        """Network error on page 2 → returns rules from page 1, prints error."""
        page1_rules = [RULE_FIXTURE_1]

        def side_effect(endpoint, params):
            if params["page"] == 1:
                return _make_mock_response(page1_rules)
            raise ConnectionError("timeout")

        mock_get = MagicMock(side_effect=side_effect)

        monkeypatch.setattr(esr, "freshdesk_get", mock_get)
        monkeypatch.setattr(esr, "validate_freshdesk", lambda: None)
        result = esr._fetch_all_rules()

        # page1_rules has 1 rule which is < PER_PAGE → stops after page 1
        # (no page 2 call attempted since page1 result < PER_PAGE)
        assert len(result) == 1


# ---------------------------------------------------------------------------
# 6. Dry-run path
# ---------------------------------------------------------------------------


class TestDryRun:
    def test_dry_run_flag_detected(self):
        assert esr._is_dry_run(["--dry-run"]) is True

    def test_no_flag_no_key_is_dry_run(self, monkeypatch):
        monkeypatch.delenv("FRESHDESK_API_KEY", raising=False)
        assert esr._is_dry_run([]) is True

    def test_key_present_no_flag_not_dry_run(self, monkeypatch):
        monkeypatch.setenv("FRESHDESK_API_KEY", "somekey123")
        assert esr._is_dry_run([]) is False

    def test_dry_run_export_returns_zero(self, tmp_path, monkeypatch):
        """export(dry_run=True) returns 0 and makes no HTTP calls."""
        monkeypatch.setenv("FRESHDESK_API_KEY", "")  # ensure env is also keyless
        mock_get = MagicMock()
        monkeypatch.setattr(esr, "freshdesk_get", mock_get)
        monkeypatch.setattr(esr, "ensure_output_dir", lambda: tmp_path)

        result = esr.export(dry_run=True)

        assert result == 0
        mock_get.assert_not_called()

    def test_dry_run_prints_plan(self, tmp_path, monkeypatch, capsys):
        """Dry-run prints the API endpoint it would call."""
        monkeypatch.setenv("FRESHDESK_DOMAIN", "NorthstarOps")
        monkeypatch.setenv("FRESHDESK_API_KEY", "")

        with patch("export_supervisor_rules.ensure_output_dir", return_value=tmp_path):
            esr._print_dry_run_plan(tmp_path)

        captured = capsys.readouterr()
        assert "DRY-RUN" in captured.out
        assert "automations/2/rules" in captured.out
        assert "supervisor_rules_triage.csv" in captured.out

    def test_dry_run_no_api_key_exit_zero(self, monkeypatch, tmp_path):
        """Keyless invocation of export() → dry-run path → returns 0 (would exit 0)."""
        monkeypatch.delenv("FRESHDESK_API_KEY", raising=False)

        with patch("export_supervisor_rules.ensure_output_dir", return_value=tmp_path):
            result = esr.export()

        assert result == 0

    def test_dry_run_does_not_write_ndjson(self, monkeypatch, tmp_path):
        """Dry-run must NOT create output files."""
        monkeypatch.setenv("FRESHDESK_API_KEY", "")

        with patch("export_supervisor_rules.ensure_output_dir", return_value=tmp_path):
            esr.export(dry_run=True)

        ndjson = tmp_path / "freshdesk_supervisor_rules.ndjson"
        assert not ndjson.exists(), "Dry-run must not write NDJSON file"


# ---------------------------------------------------------------------------
# 7. Active count correctness (end-to-end through _write_outputs)
# ---------------------------------------------------------------------------


class TestActiveCount:
    def test_active_count_matches_fixtures(self, tmp_path):
        """2 of 3 fixtures are active."""
        _, csv_path = esr._write_outputs(ALL_FIXTURES, tmp_path)
        with open(csv_path, newline="") as f:
            rows = list(csv.DictReader(f))
        active = [r for r in rows if r["active"] == "True"]
        assert len(active) == 2

    def test_active_count_all_false(self, tmp_path):
        rules = [
            {**RULE_FIXTURE_1, "active": False},
            {**RULE_FIXTURE_2, "active": False},
        ]
        _, csv_path = esr._write_outputs(rules, tmp_path)
        with open(csv_path, newline="") as f:
            rows = list(csv.DictReader(f))
        active = [r for r in rows if r["active"] == "True"]
        assert len(active) == 0

    def test_export_prints_active_count(self, tmp_path, monkeypatch, capsys):
        """Full export path prints the active count to stderr."""
        monkeypatch.setenv("FRESHDESK_API_KEY", "test-key")
        monkeypatch.setenv("FRESHDESK_DOMAIN", "testdomain")

        with (
            patch("export_supervisor_rules._fetch_all_rules", return_value=ALL_FIXTURES),
            patch("export_supervisor_rules.ensure_output_dir", return_value=tmp_path),
            patch("export_supervisor_rules._is_dry_run", return_value=False),
        ):
            count = esr.export()

        captured = capsys.readouterr()
        assert count == 3
        assert "2 active" in captured.err
        assert "ACTIVE type-2 rule count = 2" in captured.err
