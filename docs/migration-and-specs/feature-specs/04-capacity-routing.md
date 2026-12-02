---
date: 2026-04-12
plan_id: F4
title: "Feature Spec: Agent Capacity Routing"
status: draft
track: overlay
wall_clock_hours: 25
risk_level: low
dependencies:
  - "00-master-plan.md (locked)"
  - "04-testing-strategy.md (test patterns)"
feeds_into:
  - "01-multi-agent-execution.md (Sonnet loop config)"
  - "03-pr-workflow.md (PR: feature/capacity-routing)"
branch: feature/capacity-routing
parent: "[[00-master-plan]]"
---

# Feature Spec: Agent Capacity Routing

**Purpose:** Assign new conversations to the agent with the lowest current load who is below their maximum conversation capacity. Falls back to round-robin when all agents are at capacity.

**No additional gems needed.** Pure Ruby service on top of existing Chatwoot auto-assignment infrastructure.

**Reference (read-only, do NOT copy):** `../chatwoot-upstream/enterprise/app/models/agent_capacity_policy.rb`, `enterprise/app/models/inbox_capacity_limit.rb`, `enterprise/app/services/enterprise/auto_assignment/capacity_service.rb` (~25 LOC).

**Upstream auto-assignment entry points:**
- `app/models/concerns/auto_assignment_handler.rb` — called when a conversation needs assignment
- `app/services/auto_assignment/inbox_round_robin_service.rb` — the existing round-robin implementation
- `app/services/auto_assignment/agent_assignment_service.rb` — orchestrates assignment
- `app/models/inbox.rb` — `auto_assignment_config` JSONB column, `enable_auto_assignment` boolean

---

## 1. Data Model

### 1.1 Approach decision: column on InboxMember vs separate model

**Decision: Add `max_open_conversations` column directly to `inbox_members` table.**

Rationale: Simpler than a separate `CapacityPolicy` model. Each agent's capacity is inherently per-inbox (an agent might handle 10 WhatsApp conversations but only 5 email threads). The InboxMember join table is the natural place for this.

```
db/migrate/<timestamp>_overlay_capacity_add_max_open_to_inbox_members.rb

ALTER TABLE inbox_members
  ADD COLUMN max_open_conversations integer DEFAULT NULL;
  -- NULL = no limit (backwards compatible, behaves like round-robin)
```

### 1.2 Inbox assignment strategy config

Use the existing `auto_assignment_config` JSONB column on `Inbox` model. Add a key:

```json
{
  "assignment_strategy": "round_robin"  // or "capacity_aware"
}
```

No migration needed — the column already exists and accepts arbitrary JSONB.

### 1.3 Account-level default capacity (optional)

```
db/migrate/<timestamp>_overlay_capacity_add_default_capacity_to_accounts.rb

ALTER TABLE accounts
  ADD COLUMN default_agent_capacity integer DEFAULT NULL;
  -- Account-wide default. InboxMember.max_open_conversations overrides per-inbox.
  -- NULL = no default (round-robin behavior)
```

---

## 2. Model Changes

### 2.1 InboxMember additions

```ruby
# app/models/inbox_member.rb — add to existing model

# === COMMUNITY OVERLAY: Capacity Routing (start) ===
def max_capacity
  max_open_conversations || inbox.account.default_agent_capacity
end

def at_capacity?
  return false unless max_capacity

  current_open_count >= max_capacity
end

def current_open_count
  Conversation.where(
    inbox_id: inbox_id,
    assignee_id: user_id,
    status: [:open, :pending]
  ).count
end

def available_capacity
  return Float::INFINITY unless max_capacity

  [max_capacity - current_open_count, 0].max
end
# === COMMUNITY OVERLAY: Capacity Routing (end) ===
```

### 2.2 Inbox helper

```ruby
# app/models/inbox.rb — add to existing model

# === COMMUNITY OVERLAY: Capacity Routing (start) ===
def assignment_strategy
  auto_assignment_config&.dig('assignment_strategy') || 'round_robin'
end

def capacity_aware_assignment?
  assignment_strategy == 'capacity_aware'
end
# === COMMUNITY OVERLAY: Capacity Routing (end) ===
```

---

## 3. Service Layer

### 3.1 AutoAssignment::CapacityAwareHandler

```ruby
# app/services/overlay/auto_assignment/capacity_aware_handler.rb
module Overlay
  module AutoAssignment
    class CapacityAwareHandler
      attr_reader :inbox, :account

      def initialize(inbox:)
        @inbox = inbox
        @account = inbox.account
      end

      # Returns the User to assign, or nil if no agent is available.
      #
      # Algorithm:
      # 1. Get all inbox members who are online or busy (not offline)
      # 2. Filter to those below their max_open_conversations capacity
      # 3. Order by current open conversation count ASC (least loaded first)
      # 4. If no one is below capacity, return nil (falls through to unassigned)
      #
      # Ties broken by: oldest InboxMember (first added to inbox gets priority)
      def find_available_agent
        available_members = inbox_members_below_capacity

        return nil if available_members.empty?

        # Pick the agent with the fewest open conversations
        best = available_members.min_by { |m| [m.current_open_count, m.id] }
        best&.user
      end

      # For reporting: return all members with their capacity stats
      def capacity_report
        inbox.inbox_members.includes(:user).map do |member|
          {
            user_id: member.user_id,
            user_name: member.user.name,
            max_capacity: member.max_capacity,
            current_open: member.current_open_count,
            available: member.available_capacity,
            at_capacity: member.at_capacity?,
            online: agent_online?(member.user_id)
          }
        end
      end

      private

      def inbox_members_below_capacity
        inbox.inbox_members.includes(:user).select do |member|
          agent_online?(member.user_id) && !member.at_capacity?
        end
      end

      def agent_online?(user_id)
        # Use Chatwoot's existing OnlineStatusTracker
        status = OnlineStatusTracker.get_status(account.id, user_id)
        %w[online busy].include?(status)
      end
    end
  end
end
```

### 3.2 Integration with existing auto-assignment

Chatwoot's `AutoAssignmentHandler` concern (in `app/models/concerns/auto_assignment_handler.rb`) is where conversations get assigned. We need to hook into it.

```ruby
# app/models/concerns/overlay/capacity_auto_assignment.rb
module Overlay
  module CapacityAutoAssignment
    extend ActiveSupport::Concern

    # Override or wrap the existing auto_assign method
    # This concern is prepended to Conversation
    def auto_assign_agent
      return super unless inbox&.capacity_aware_assignment?

      handler = Overlay::AutoAssignment::CapacityAwareHandler.new(inbox: inbox)
      agent = handler.find_available_agent

      if agent
        update!(assignee: agent)
      else
        # No one below capacity — leave unassigned (or fall back to round-robin)
        super if inbox.auto_assignment_config&.dig('fallback_to_round_robin')
        # Otherwise conversation stays unassigned
      end
    end
  end
end
```

Include in Conversation model:

```ruby
# In app/models/conversation.rb
prepend Overlay::CapacityAutoAssignment
```

### 3.3 Rebalance on conversation resolution

When a conversation is resolved, the agent's load drops. If there are unassigned conversations waiting, we could auto-assign one. This is a v2 enhancement — flag but don't build in v1.

---

## 4. Controller

### 4.1 Inbox settings update (existing controller)

The existing `InboxesController#update` already accepts `auto_assignment_config` as a JSONB param. We just need to ensure `assignment_strategy` is included in the permitted keys.

Verify: `app/controllers/api/v1/accounts/inboxes_controller.rb` — check that `auto_assignment_config` is in `permitted_params`. If not, add it.

### 4.2 InboxMember capacity update

The existing `InboxMembersController` manages adding/removing agents from inboxes. We need to extend it to accept `max_open_conversations`.

```ruby
# In existing app/controllers/api/v1/accounts/inbox_members_controller.rb
# Add to permitted params:
# === COMMUNITY OVERLAY: Capacity Routing (start) ===
# params.permit(:user_id, :max_open_conversations)
# === COMMUNITY OVERLAY: Capacity Routing (end) ===
```

Or create a new endpoint:

```ruby
# app/controllers/api/v1/accounts/overlay/capacity_controller.rb
module Api::V1::Accounts::Overlay
  class CapacityController < Api::V1::Accounts::BaseController
    before_action :authorize_request

    def show
      # GET /api/v1/accounts/:account_id/overlay/inboxes/:inbox_id/capacity
      # Returns capacity report for all agents in the inbox
      handler = Overlay::AutoAssignment::CapacityAwareHandler.new(inbox: inbox)
      render json: { data: handler.capacity_report }
    end

    def update
      # PATCH /api/v1/accounts/:account_id/overlay/inboxes/:inbox_id/capacity
      # Body: { members: [{ user_id: 1, max_open_conversations: 10 }, ...] }
      update_member_capacities
      head :ok
    end

    private

    def authorize_request
      authorize inbox, :update?
    end

    def inbox
      @inbox ||= Current.account.inboxes.find(params[:inbox_id])
    end

    def update_member_capacities
      params[:members].each do |member_params|
        inbox_member = inbox.inbox_members.find_by!(user_id: member_params[:user_id])
        inbox_member.update!(max_open_conversations: member_params[:max_open_conversations])
      end
    end
  end
end
```

---

## 5. Routes

```ruby
# config/routes.rb — inside accounts scope
# === COMMUNITY OVERLAY: Capacity Routing (start) ===
namespace :overlay do
  resources :inboxes, only: [] do
    resource :capacity, only: [:show, :update], controller: 'capacity'
  end
end
# === COMMUNITY OVERLAY: Capacity Routing (end) ===
```

---

## 6. Pundit Policy

Uses existing `InboxPolicy#update?` for capacity management (admin-only or inbox_manage permission from F2).

No new policy file needed — the CapacityController delegates to `authorize inbox, :update?`.

---

## 7. Frontend

### 7.1 Component tree

```
app/javascript/dashboard/components-next/overlay/capacity/
  InboxAssignmentStrategy.vue     -- dropdown: round_robin | capacity_aware (in inbox settings)
  AgentCapacityTable.vue          -- table of agents with capacity inputs (in inbox settings)
  AgentCapacityRow.vue            -- single row: agent name, current load bar, max input
  CapacityIndicator.vue           -- small badge showing load/max on agent list views
  useCapacity.js                  -- composable: fetch/update capacity data
```

### 7.2 Integration points in existing UI

1. **Inbox Settings page** (`app/javascript/dashboard/routes/dashboard/settings/inbox/`): Add InboxAssignmentStrategy dropdown and AgentCapacityTable below the existing "Auto Assignment" toggle.

2. **Agent list** (in sidebar or conversations view): Add CapacityIndicator badge showing `currentLoad/maxCapacity` next to each agent name when capacity_aware is enabled.

### 7.3 Pinia store

```
app/javascript/dashboard/store-next/overlay/capacity.js
```

State: `{ capacityData: {}, loading: false }`
Actions: `fetchCapacity(accountId, inboxId)`, `updateCapacity(accountId, inboxId, members)`
Getters: `agentCapacityForInbox(inboxId)`

### 7.4 UI behavior

- **Assignment strategy dropdown:** Shows in inbox settings when `enable_auto_assignment` is true. Options: "Round Robin (default)" and "Capacity-Aware".
- **Agent capacity table:** Appears when strategy is "capacity_aware". Lists all agents assigned to the inbox. Each row: agent avatar+name, current open conversations (live number), max capacity (editable number input, blank = unlimited), visual load bar (percentage fill, green < 70%, yellow 70-90%, red > 90%).
- **Fallback toggle:** Checkbox "Fall back to round-robin when all agents are at capacity" (maps to `auto_assignment_config.fallback_to_round_robin`).
- **Save button:** Batch updates all agent capacities in one API call.

### 7.5 Route registration

No new route needed — the capacity UI is embedded within the existing inbox settings page. The InboxAssignmentStrategy and AgentCapacityTable components are conditionally rendered inside the inbox edit view.

---

## 8. Test Matrix

### 8.1 Model specs

| Test file | Test description | Assertion |
|-----------|-----------------|-----------|
| `spec/overlay/models/inbox_member_capacity_spec.rb` | max_capacity returns column value when set | `expect(member.max_capacity).to eq(10)` |
| same | max_capacity falls back to account default | When column is nil and account has default |
| same | max_capacity returns nil when both are nil | No limit |
| same | at_capacity? returns true when at limit | 10 open convos, max = 10 |
| same | at_capacity? returns false when below limit | 7 open convos, max = 10 |
| same | at_capacity? returns false when no limit | max = nil |
| same | current_open_count counts open + pending | Not resolved or snoozed |
| same | available_capacity returns correct number | max - current |
| same | available_capacity returns Infinity when no limit | |

### 8.2 Service specs

| Test file | Test description | Assertion |
|-----------|-----------------|-----------|
| `spec/overlay/services/auto_assignment/capacity_aware_handler_spec.rb` | **5 agents, varied capacity, 100 conversations** | Create 5 agents with capacities [5, 10, 15, 10, 5]. Assign 100 conversations sequentially. Verify distribution: agents with higher capacity get more conversations. No agent exceeds their max. |
| same | Picks agent with lowest current load | Two agents both below capacity, one has 3 open, other has 7. Assigns to the one with 3. |
| same | Skips offline agents | Agent with 0 load but offline is not selected. |
| same | Returns nil when all at capacity | All agents at max. Returns nil. |
| same | Returns nil when no inbox members | Empty inbox. Returns nil. |
| same | Ignores agents with resolved/snoozed conversations | Resolved convos don't count toward load. |
| same | Tie-breaking: agent with lower ID (earliest added) wins | Two agents with same load, verify deterministic selection. |
| same | capacity_report returns accurate data | Verify all fields: user_id, max, current, available, at_capacity, online. |

### 8.3 Integration specs

| Test file | Test description |
|-----------|-----------------|
| `spec/overlay/integration/capacity_auto_assignment_spec.rb` | Conversation in capacity_aware inbox gets assigned to least-loaded agent |
| same | Conversation in round_robin inbox still uses round-robin |
| same | Capacity-aware with fallback_to_round_robin assigns via round-robin when all at capacity |
| same | Capacity-aware without fallback leaves conversation unassigned when all at capacity |

### 8.4 Controller specs

| Test file | Test description |
|-----------|-----------------|
| `spec/overlay/controllers/capacity_controller_spec.rb` | Admin can view capacity report |
| same | Admin can update agent capacities |
| same | Agent without inbox_manage gets 403 |
| same | Capacity data scoped to current account |
| same | Invalid user_id in update returns 404 |
| same | Negative max_open_conversations rejected |

### 8.5 Load simulation test

| Test file | Test description |
|-----------|-----------------|
| `spec/overlay/services/auto_assignment/capacity_load_test_spec.rb` | Simulate 100 conversations across 5 agents with capacities [5, 10, 15, 10, 5] |
| same | After 45 assignments, no agent exceeds capacity |
| same | When all at capacity (45 total), 46th conversation is unassigned |
| same | After resolving 5 conversations, next assignment goes to the freed agent |
| same | Distribution is proportional to capacity (not equal split) |

### 8.6 Frontend specs (Vitest)

| Test file | Test description |
|-----------|-----------------|
| `spec/overlay/frontend/capacity/InboxAssignmentStrategy.spec.js` | Dropdown renders with correct options |
| `spec/overlay/frontend/capacity/AgentCapacityTable.spec.js` | Table shows all agents with current load |
| same | Editing capacity and saving triggers API call |
| `spec/overlay/frontend/capacity/CapacityIndicator.spec.js` | Shows green/yellow/red based on load percentage |

---

## 9. Edge Cases

1. **Race condition on assignment:** Two conversations created simultaneously could both be assigned to the same agent, pushing them over capacity. Mitigation: The capacity check is a point-in-time snapshot. A database-level lock or advisory lock around assignment would prevent this but adds latency. For v1, accept occasional over-assignment by 1-2 conversations. Monitor in production.
2. **Agent goes offline after assignment:** The conversation stays assigned. The agent's current_open_count still includes it. This is correct behavior — the agent should handle it when they come back online or the conversation should be manually reassigned.
3. **Conversation transferred between inboxes:** If a conversation moves from inbox A (capacity_aware) to inbox B (round_robin), the assignment should follow inbox B's strategy. The current implementation handles this because auto_assign_agent checks the conversation's current inbox.
4. **Zero capacity:** Setting `max_open_conversations: 0` means the agent can never be auto-assigned. They can still be manually assigned. This is intentional — use for agents who should only handle escalations.
5. **Null capacity in capacity_aware mode:** Agent has `max_open_conversations: NULL` and no account default. Treated as unlimited capacity — this agent will absorb all overflow. Could be undesirable. Document that admins should set explicit limits when using capacity_aware mode.

---

## 10. Upstream Rebase Impact Assessment

**Risk: LOW-MEDIUM.**

- **InboxMember model** gets a new column (low risk) and new methods (concern, low conflict risk).
- **Inbox model** gets helper methods (concern, low conflict risk).
- **Conversation model** gets a `prepend` for the auto_assignment override. This is the riskiest touch — if upstream changes the auto_assign method signature, the prepend may break. Verify after every rebase.
- **InboxMembersController** may need param whitelist update — small change, easy to re-add.
- **New files** (CapacityAwareHandler, CapacityController) are in `overlay/` namespace — no conflict.

**Rebase action:** After rebase, verify:
1. `prepend Overlay::CapacityAutoAssignment` still in Conversation
2. `auto_assignment_handler.rb` concern hasn't changed the method signature
3. InboxMember still has the capacity methods
4. Run full capacity test suite

---

## 11. Security Considerations

1. **Capacity management is admin-only** — delegates to existing InboxPolicy#update?
2. **No information leak:** The capacity report shows agent load counts (open conversation counts). This is admin-only data, not visible to regular agents.
3. **Input validation:** `max_open_conversations` must be a non-negative integer or null. Reject negative values.
4. **No denial-of-service vector:** Setting capacity to 0 for all agents doesn't crash the system — conversations just stay unassigned. The admin can manually assign or fix the capacities.

---

## 12. Definition of Done

- [ ] Migration adds `max_open_conversations` to `inbox_members`
- [ ] Migration adds `default_agent_capacity` to `accounts`
- [ ] InboxMember has capacity helper methods (max_capacity, at_capacity?, current_open_count, available_capacity)
- [ ] Inbox has assignment_strategy and capacity_aware_assignment? helpers
- [ ] CapacityAwareHandler service correctly selects least-loaded agent below capacity
- [ ] Overlay::CapacityAutoAssignment concern prepended to Conversation
- [ ] Capacity-aware assignment works for new conversations in capacity_aware inboxes
- [ ] Round-robin still works for inboxes with round_robin strategy
- [ ] Fallback to round-robin works when all agents at capacity (if configured)
- [ ] CapacityController returns accurate capacity report
- [ ] CapacityController allows admin to update member capacities
- [ ] All model specs pass (capacity helpers)
- [ ] All service specs pass (handler, load simulation with 100 conversations)
- [ ] All integration specs pass (end-to-end assignment flow)
- [ ] All controller specs pass (auth, CRUD, validation)
- [ ] Vue InboxAssignmentStrategy dropdown renders in inbox settings
- [ ] Vue AgentCapacityTable shows agents with load bars and editable capacity
- [ ] Vitest frontend specs pass
- [ ] `OVERLAY.md` entry written
