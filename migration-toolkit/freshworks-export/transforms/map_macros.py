"""Map Freshdesk scenario automations (macros) to Chatwoot macros.

Freshdesk macro actions have a `name` (action type) and `value`.
Chatwoot macro actions have `action_name` and `action_params`.

Action mapping:
  ticket_type     -> Not directly mappable (log as custom attribute update)
  group_id        -> assign_team (needs group->team ID mapping at import time)
  responder_id    -> assign_agent
  priority        -> assign_priority  (1=low, 2=medium, 3=high, 4=urgent)
  status          -> update_status    (Chatwoot: 0=open, 1=resolved, 2=pending)
  add_tag         -> add_label
  add_note        -> send_message (private note)

Actions without a Chatwoot equivalent are preserved with
action_name="unsupported" for manual review.
"""

from __future__ import annotations

import json
from pathlib import Path


# Freshdesk action name -> Chatwoot action_name
_ACTION_MAP: dict[str, str] = {
    "group_id": "assign_team",
    "responder_id": "assign_agent",
    "priority": "assign_priority",
    "status": "update_status",
    "add_tag": "add_label",
    "add_note": "send_message",
    "ticket_type": "unsupported",
}

# Freshdesk priority int -> Chatwoot priority string
_PRIORITY_MAP: dict[int, str] = {
    1: "low",
    2: "medium",
    3: "high",
    4: "urgent",
}

# Freshdesk status int -> Chatwoot status string
_STATUS_MAP: dict[int, str] = {
    2: "open",  # FD Open -> CW open
    3: "pending",  # FD Pending -> CW pending
    4: "resolved",  # FD Resolved -> CW resolved
    5: "resolved",  # FD Closed -> CW resolved (no separate closed in CW)
}


def _map_action(fd_action: dict) -> dict:
    """Map a single Freshdesk action to Chatwoot macro action format."""
    fd_name = fd_action.get("name", "")
    fd_value = fd_action.get("value")

    cw_name = _ACTION_MAP.get(fd_name, "unsupported")

    # Transform value based on action type
    cw_params: list = []
    if cw_name == "assign_priority" and isinstance(fd_value, int):
        cw_params = [_PRIORITY_MAP.get(fd_value, "medium")]
    elif cw_name == "update_status" and isinstance(fd_value, int):
        cw_params = [_STATUS_MAP.get(fd_value, "open")]
    elif cw_name == "add_label" and fd_value:
        label = str(fd_value).lower().replace(" ", "_")
        cw_params = [label]
    elif fd_value is not None:
        cw_params = [fd_value]

    return {
        "action_name": cw_name,
        "action_params": cw_params,
        "freshdesk_action_name": fd_name,
        "freshdesk_action_value": fd_value,
    }


def run(input_dir: Path, output_dir: Path) -> dict:
    """Read Freshdesk macros NDJSON, write Chatwoot macros JSON."""
    input_file = input_dir / "freshdesk_macros.ndjson"
    output_file = output_dir / "macros.json"

    if not input_file.exists():
        print(f"[map_macros] SKIP: {input_file} not found")
        return {"total": 0, "mapped": 0, "unsupported_actions": 0}

    total = 0
    unsupported_actions = 0
    macros: list[dict] = []

    with open(input_file, "r") as f:
        for line in f:
            line = line.strip()
            if not line:
                continue
            record = json.loads(line)
            total += 1

            fd_actions = record.get("actions", [])
            cw_actions = []
            for a in fd_actions:
                mapped = _map_action(a)
                if mapped["action_name"] == "unsupported":
                    unsupported_actions += 1
                cw_actions.append(mapped)

            macros.append(
                {
                    "name": record.get("name", f"macro_{total}"),
                    "actions": cw_actions,
                    "visibility": "global",  # Chatwoot: global or personal
                    "freshdesk_id": record.get("id"),
                    "freshdesk_description": record.get("description"),
                }
            )

    with open(output_file, "w") as f:
        json.dump(macros, f, indent=2)

    stats = {
        "total": total,
        "mapped": len(macros),
        "unsupported_actions": unsupported_actions,
    }
    print(f"[map_macros] {stats}")
    return stats


if __name__ == "__main__":
    base = Path(__file__).resolve().parent.parent / "output"
    out = base / "transformed"
    out.mkdir(parents=True, exist_ok=True)
    run(base, out)
