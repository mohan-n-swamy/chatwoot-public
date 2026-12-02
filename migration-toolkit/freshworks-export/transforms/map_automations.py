"""Map Freshdesk Dispatchr/Observer rules to Chatwoot automation_rules.

Freshdesk automation structure:
  - automation_type: "dispatch" (on create) or "observer" (on update)
  - conditions: [{name, match_type, properties: [{field_name, operator, value}]}]
  - actions: [{field_name, value, ...}]

Chatwoot automation_rules structure:
  - event_name: "conversation_created" | "conversation_updated" | "message_created"
  - conditions: [{attribute_key, filter_operator, values, query_operator}]
  - actions: [{action_name, action_params}]

Condition field mapping (Freshdesk -> Chatwoot):
  status       -> status
  priority     -> priority
  source       -> Not directly mappable (log for manual review)
  group_id     -> team_id
  responder_id -> assignee_id
  cf_*         -> custom attribute key (strip cf_ prefix)

Condition operator mapping:
  in           -> equal_to
  not_in       -> not_equal_to
  is           -> equal_to
  contains     -> contains

Action mapping: same as map_macros._ACTION_MAP.

Automations with unmappable webhook actions (trigger_webhook) are
tagged needs_manual_review=True.
"""

from __future__ import annotations

import json
from pathlib import Path


# Freshdesk automation_type -> Chatwoot event_name
_EVENT_MAP: dict[str, str] = {
    "dispatch": "conversation_created",
    "observer": "conversation_updated",
}

# Freshdesk condition operator -> Chatwoot filter_operator
_OPERATOR_MAP: dict[str, str] = {
    "in": "equal_to",
    "not_in": "not_equal_to",
    "is": "equal_to",
    "is_not": "not_equal_to",
    "contains": "contains",
    "does_not_contain": "does_not_contain",
    "starts_with": "starts_with",
    "ends_with": "ends_with",
}

# Freshdesk condition field -> Chatwoot attribute_key
_FIELD_MAP: dict[str, str] = {
    "status": "status",
    "priority": "priority",
    "group_id": "team_id",
    "responder_id": "assignee_id",
    "ticket_type": "unsupported",
    "source": "unsupported",
}

# Freshdesk action field_name -> Chatwoot action_name
_ACTION_MAP: dict[str, str] = {
    "group_id": "assign_team",
    "responder_id": "assign_agent",
    "priority": "assign_priority",
    "status": "update_status",
    "add_tag": "add_label",
    "add_note": "send_message",
    "trigger_webhook": "unsupported",
    "ticket_type": "unsupported",
    "send_email": "send_email_to_team",
}

# Freshdesk status int -> Chatwoot status string
_STATUS_MAP: dict[int, str] = {
    2: "open",
    3: "pending",
    4: "resolved",
    5: "resolved",
}

# Freshdesk priority int -> Chatwoot priority string
_PRIORITY_MAP: dict[int, str] = {
    1: "low",
    2: "medium",
    3: "high",
    4: "urgent",
}


def _map_condition(prop: dict, match_type: str) -> dict:
    """Map a single Freshdesk condition property to Chatwoot format."""
    fd_field = prop.get("field_name", "")

    # Handle custom fields (cf_*)
    if fd_field.startswith("cf_"):
        cw_key = fd_field[3:]  # strip cf_ prefix
    else:
        cw_key = _FIELD_MAP.get(fd_field, "unsupported")

    fd_operator = prop.get("operator", "in")
    cw_operator = _OPERATOR_MAP.get(fd_operator, "equal_to")

    values = prop.get("value", [])
    if not isinstance(values, list):
        values = [values]

    # Map status/priority values
    if fd_field == "status":
        values = [_STATUS_MAP.get(v, v) if isinstance(v, int) else v for v in values]
    elif fd_field == "priority":
        values = [_PRIORITY_MAP.get(v, v) if isinstance(v, int) else v for v in values]

    return {
        "attribute_key": cw_key,
        "filter_operator": cw_operator,
        "values": values,
        "query_operator": "AND" if match_type == "all" else "OR",
        "freshdesk_field": fd_field,
    }


def _map_action(fd_action: dict) -> dict:
    """Map a single Freshdesk automation action to Chatwoot format."""
    fd_name = fd_action.get("field_name", "")
    fd_value = fd_action.get("value")

    cw_name = _ACTION_MAP.get(fd_name, "unsupported")

    cw_params: list = []
    if fd_value is not None:
        cw_params = [fd_value]

    return {
        "action_name": cw_name,
        "action_params": cw_params,
        "freshdesk_action_name": fd_name,
    }


def run(input_dir: Path, output_dir: Path) -> dict:
    """Read Freshdesk automations NDJSON, write Chatwoot automation_rules JSON."""
    input_file = input_dir / "freshdesk_automations.ndjson"
    output_file = output_dir / "automation_rules.json"

    if not input_file.exists():
        print(f"[map_automations] SKIP: {input_file} not found")
        return {"total": 0, "mapped": 0, "needs_review": 0}

    total = 0
    needs_review = 0
    rules: list[dict] = []

    with open(input_file, "r") as f:
        for line in f:
            line = line.strip()
            if not line:
                continue
            record = json.loads(line)
            total += 1

            automation_type = record.get("automation_type", "dispatch")
            event_name = _EVENT_MAP.get(automation_type, "conversation_created")

            # Map conditions
            cw_conditions: list[dict] = []
            fd_conditions = record.get("conditions", [])
            for condition_set in fd_conditions:
                match_type = condition_set.get("match_type", "all")
                for prop in condition_set.get("properties", []):
                    cw_conditions.append(_map_condition(prop, match_type))

            # Map actions
            cw_actions: list[dict] = []
            has_unsupported = False
            for fd_action in record.get("actions", []):
                mapped = _map_action(fd_action)
                if mapped["action_name"] == "unsupported":
                    has_unsupported = True
                cw_actions.append(mapped)

            if has_unsupported:
                needs_review += 1

            rules.append(
                {
                    "name": record.get("name", f"automation_{total}"),
                    "description": record.get("description")
                    or f"Imported from Freshdesk {automation_type} rule",
                    "event_name": event_name,
                    "conditions": cw_conditions,
                    "actions": cw_actions,
                    "active": record.get("active", False),
                    "needs_manual_review": has_unsupported,
                    "freshdesk_id": record.get("id"),
                    "freshdesk_type": automation_type,
                }
            )

    with open(output_file, "w") as f:
        json.dump(rules, f, indent=2)

    stats = {"total": total, "mapped": len(rules), "needs_review": needs_review}
    print(f"[map_automations] {stats}")
    return stats


if __name__ == "__main__":
    base = Path(__file__).resolve().parent.parent / "output"
    out = base / "transformed"
    out.mkdir(parents=True, exist_ok=True)
    run(base, out)
