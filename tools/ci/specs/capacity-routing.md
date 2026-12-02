# Spec: Capacity-Aware Agent Routing

You are implementing capacity-aware agent assignment for Chatwoot. You read ONLY this file. No other plan docs exist for you.

## Goal

Assign new conversations to the agent with the lowest current load who is below their per-inbox maximum conversation capacity. Fall back to round-robin when all agents are at capacity.

## Branch

`feature/capacity-routing` (from `community-overlay`)

## Context

Chatwoot's existing auto-assignment is round-robin only. We add a second strategy: capacity-aware. No new gems needed — pure Ruby on top of existing infrastructure.

**Upstream files to READ (not copy):**
- `app/models/concerns/auto_assignment_handler.rb` — where conversations get assigned
- `app/services/auto_assignment/inbox_round_robin_service.rb` — existing round-robin
- `app/models/inbox.rb` — has `auto_assignment_config` JSONB column, `enable_auto_assignment` boolean
- `app/models/inbox_member.rb` — join table between Inbox and User (agent)

**All new code goes in `overlay/` tree or uses `Overlay::` namespace.**

---

## Step-by-step implementation order (TDD)

Do these IN ORDER. Write tests BEFORE implementation for each step. Run tests after each step to confirm green.

### Step 1: Migration — add max_open_conversations to inbox_members

```ruby
# overlay/db/migrate/YYYYMMDDHHMMSS_overlay_capacity_add_max_open_to_inbox_members.rb
class OverlayCapacityAddMaxOpenToInboxMembers < ActiveRecord::Migration[7.0]
  def change
    add_column :inbox_members, :max_open_conversations, :integer, default: nil
  end
end
```

### Step 2: Migration — add default_agent_capacity to accounts

```ruby
# overlay/db/migrate/YYYYMMDDHHMMSS_overlay_capacity_add_default_capacity_to_accounts.rb
class OverlayCapacityAddDefaultCapacityToAccounts < ActiveRecord::Migration[7.0]
  def change
    add_column :accounts, :default_agent_capacity, :integer, default: nil
  end
end
```

### Step 3: InboxMember capacity methods

Add these methods to InboxMember. Use a concern file to keep changes isolated.

```ruby
# overlay/app/models/concerns/overlay/inbox_member_capacity.rb
module Overlay
  module InboxMemberCapacity
    extend ActiveSupport::Concern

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
  end
end
```

Include in InboxMember model:
```ruby
# In app/models/inbox_member.rb — add this line:
include Overlay::InboxMemberCapacity
```

### Step 4: Inbox assignment strategy helpers

```ruby
# overlay/app/models/concerns/overlay/inbox_capacity_config.rb
module Overlay
  module InboxCapacityConfig
    extend ActiveSupport::Concern

    def assignment_strategy
      auto_assignment_config&.dig('assignment_strategy') || 'round_robin'
    end

    def capacity_aware_assignment?
      assignment_strategy == 'capacity_aware'
    end
  end
end
```

Include in Inbox model:
```ruby
# In app/models/inbox.rb — add this line:
include Overlay::InboxCapacityConfig
```

### Step 5: CapacityAwareHandler service

This is the core service. It picks the least-loaded agent below capacity.

```ruby
# overlay/app/services/overlay/auto_assignment/capacity_aware_handler.rb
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
      # 3. Pick the one with the fewest current open conversations
      # 4. Tie-break by lowest InboxMember id (earliest added)
      # 5. If no one is below capacity, return nil
      def find_available_agent
        available = inbox_members_below_capacity
        return nil if available.empty?

        best = available.min_by { |m| [m.current_open_count, m.id] }
        best&.user
      end

      # Returns capacity stats for all agents in the inbox (for admin dashboard)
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
        status = OnlineStatusTracker.get_status(account.id, user_id)
        %w[online busy].include?(status)
      end
    end
  end
end
```

### Step 6: CapacityAutoAssignment concern (hooks into Conversation)

This concern is prepended to Conversation to override `auto_assign_agent`.

```ruby
# overlay/app/models/concerns/overlay/capacity_auto_assignment.rb
module Overlay
  module CapacityAutoAssignment
    extend ActiveSupport::Concern

    def auto_assign_agent
      return super unless inbox&.capacity_aware_assignment?

      handler = Overlay::AutoAssignment::CapacityAwareHandler.new(inbox: inbox)
      agent = handler.find_available_agent

      if agent
        update!(assignee: agent)
      elsif inbox.auto_assignment_config&.dig('fallback_to_round_robin')
        super
      end
      # else: conversation stays unassigned
    end
  end
end
```

Include in Conversation model:
```ruby
# In app/models/conversation.rb — add near the top:
prepend Overlay::CapacityAutoAssignment
```

### Step 7: CapacityController (API)

```ruby
# overlay/app/controllers/api/v1/accounts/overlay/capacity_controller.rb
module Api::V1::Accounts::Overlay
  class CapacityController < Api::V1::Accounts::BaseController
    before_action :authorize_request

    # GET /api/v1/accounts/:account_id/overlay/inboxes/:inbox_id/capacity
    def show
      handler = Overlay::AutoAssignment::CapacityAwareHandler.new(inbox: inbox)
      render json: { data: handler.capacity_report }
    end

    # PATCH /api/v1/accounts/:account_id/overlay/inboxes/:inbox_id/capacity
    # Body: { members: [{ user_id: 1, max_open_conversations: 10 }, ...] }
    def update
      params[:members].each do |member_params|
        inbox_member = inbox.inbox_members.find_by!(user_id: member_params[:user_id])
        max = member_params[:max_open_conversations]

        if max.present? && max.to_i < 0
          render json: { error: 'max_open_conversations must be non-negative' }, status: :unprocessable_entity
          return
        end

        inbox_member.update!(max_open_conversations: max)
      end
      head :ok
    end

    private

    def authorize_request
      authorize inbox, :update?
    end

    def inbox
      @inbox ||= Current.account.inboxes.find(params[:inbox_id])
    end
  end
end
```

### Step 8: Routes

```ruby
# config/routes.rb — inside the accounts scope, add:
# === COMMUNITY OVERLAY: Capacity Routing (start) ===
namespace :overlay do
  resources :inboxes, only: [] do
    resource :capacity, only: [:show, :update], controller: 'capacity'
  end
end
# === COMMUNITY OVERLAY: Capacity Routing (end) ===
```

### Step 9: Vue — InboxAssignmentStrategy dropdown

```
overlay/app/javascript/dashboard/components-next/overlay/capacity/
  InboxAssignmentStrategy.vue     -- dropdown in inbox settings: round_robin | capacity_aware
  AgentCapacityTable.vue          -- table of agents with capacity inputs
  AgentCapacityRow.vue            -- single row: agent name, load bar, max capacity input
  CapacityIndicator.vue           -- small badge showing load/max
  useCapacity.js                  -- composable: fetchCapacity, updateCapacity
```

**InboxAssignmentStrategy.vue:**
- Renders inside inbox settings page when `enable_auto_assignment` is true
- Dropdown with options: "Round Robin (default)" and "Capacity-Aware"
- Saves to `auto_assignment_config.assignment_strategy` via existing inbox update API

**AgentCapacityTable.vue:**
- Appears when strategy is "capacity_aware"
- Lists all agents assigned to the inbox
- Each row shows: agent avatar + name, current open conversations (live), max capacity (editable number input, blank = unlimited), visual load bar (green < 70%, yellow 70-90%, red > 90%)
- Checkbox: "Fall back to round-robin when all at capacity" (maps to `auto_assignment_config.fallback_to_round_robin`)
- Save button: batch-updates all capacities in one PATCH call

**Pinia store:**
```
overlay/app/javascript/dashboard/store-next/overlay/capacity.js
```
State: `{ capacityData: {}, loading: false }`
Actions: `fetchCapacity(accountId, inboxId)`, `updateCapacity(accountId, inboxId, members)`

### Step 10: Integrate into inbox settings page

The capacity UI is embedded in the existing inbox edit view. Find the inbox settings component (under `app/javascript/dashboard/routes/dashboard/settings/inbox/`) and conditionally render InboxAssignmentStrategy + AgentCapacityTable below the "Auto Assignment" toggle.

No new route registration needed — this lives within the existing inbox settings page.

---

## Test matrix

Write ALL tests before or alongside implementation. Every test file below is mandatory.

### Model specs

File: `spec/overlay/models/inbox_member_capacity_spec.rb`

| Test | Assertion |
|------|-----------|
| max_capacity returns column value when set | `expect(member.max_capacity).to eq(10)` |
| max_capacity falls back to account default when column is nil | Account has default 15, member has nil |
| max_capacity returns nil when both are nil | No limit enforced |
| at_capacity? true when at limit | 10 open, max = 10 |
| at_capacity? false when below limit | 7 open, max = 10 |
| at_capacity? false when no limit set | max = nil |
| current_open_count counts only open + pending | Not resolved, not snoozed |
| available_capacity returns correct remainder | max 10, current 7 = 3 |
| available_capacity returns Infinity when no limit | max = nil |

### Service specs

File: `spec/overlay/services/auto_assignment/capacity_aware_handler_spec.rb`

| Test | Details |
|------|---------|
| Picks agent with lowest current load | Two agents below capacity, one has 3 open, other has 7. Assigns to the one with 3. |
| Skips offline agents | Agent with 0 load but offline is not selected. |
| Returns nil when all at capacity | All agents at max. Returns nil. |
| Returns nil when no inbox members | Empty inbox. |
| Ignores resolved/snoozed conversations in load count | Resolved convos don't inflate load. |
| Tie-breaking: lower ID wins | Two agents same load, verify deterministic. |
| capacity_report returns accurate data | All fields present and correct. |

### Load simulation test

File: `spec/overlay/services/auto_assignment/capacity_load_test_spec.rb`

This is the KEY validation. Simulate realistic load:

```ruby
# Create 5 agents with capacities [5, 10, 15, 10, 5] = 45 total capacity
# Stub all agents as online
# Assign 100 conversations sequentially, calling find_available_agent for each
# Assertions:
#   - After 45 assignments, no agent exceeds their capacity
#   - Agent with cap=15 has 15 conversations, agent with cap=5 has 5
#   - 46th conversation returns nil (all at capacity)
#   - After resolving 5 conversations from one agent, next call assigns to that agent
#   - Distribution is proportional to capacity, not equal split
```

### Integration specs

File: `spec/overlay/integration/capacity_auto_assignment_spec.rb`

| Test | Details |
|------|---------|
| Conversation in capacity_aware inbox assigned to least-loaded agent | End-to-end: create inbox, set strategy, create conversation, verify assignee |
| Conversation in round_robin inbox still uses round-robin | Strategy = round_robin, verify original behavior |
| Fallback to round-robin when all at capacity and flag is on | All agents full + fallback_to_round_robin = true |
| Unassigned when all at capacity and no fallback | All agents full + no fallback flag |

### Controller specs

File: `spec/overlay/controllers/capacity_controller_spec.rb`

| Test | Details |
|------|---------|
| Admin can view capacity report | GET returns 200 with agent data |
| Admin can update agent capacities | PATCH with members array returns 200 |
| Agent without inbox_manage gets 403 | Forbidden |
| Capacity data scoped to current account | Can't see other account's data |
| Invalid user_id in update returns 404 | User not in inbox |
| Negative max_open_conversations rejected | Returns 422 |

### Frontend specs (Vitest)

| File | Test |
|------|------|
| `InboxAssignmentStrategy.spec.js` | Dropdown renders with correct options |
| `AgentCapacityTable.spec.js` | Table shows all agents with current load |
| `AgentCapacityTable.spec.js` | Editing capacity and saving triggers API call |
| `CapacityIndicator.spec.js` | Shows green/yellow/red based on load percentage |

---

## Edge cases to handle

1. **Race condition:** Two conversations assigned simultaneously could both go to the same agent, pushing 1-2 over capacity. Acceptable in v1. The count is a point-in-time snapshot.
2. **Agent goes offline after assignment:** Conversation stays assigned. Correct behavior.
3. **Zero capacity (`max_open_conversations: 0`):** Agent can never be auto-assigned. Can still be manually assigned. Intentional for escalation-only agents.
4. **Null capacity in capacity_aware mode:** Treated as unlimited. Agent absorbs overflow. Document this.
5. **Conversation transferred between inboxes:** New inbox's strategy applies. Current implementation handles this.

## Security

- Capacity management is admin-only (delegates to `InboxPolicy#update?`)
- Capacity report shows agent load counts — admin-only data
- `max_open_conversations` must be non-negative integer or null. Reject negatives.

## Definition of done

All of these must be true before this track is complete:

- [ ] Migration adds `max_open_conversations` to `inbox_members`
- [ ] Migration adds `default_agent_capacity` to `accounts`
- [ ] InboxMember has capacity helpers (max_capacity, at_capacity?, current_open_count, available_capacity)
- [ ] Inbox has assignment_strategy and capacity_aware_assignment? helpers
- [ ] CapacityAwareHandler selects least-loaded agent below capacity
- [ ] Overlay::CapacityAutoAssignment concern prepended to Conversation
- [ ] Capacity-aware assignment works for new conversations
- [ ] Round-robin still works for round_robin inboxes (no regression)
- [ ] Fallback to round-robin works when configured
- [ ] CapacityController returns accurate capacity report
- [ ] CapacityController allows admin to update member capacities
- [ ] All model specs pass
- [ ] All service specs pass (including 100-conversation load simulation)
- [ ] All integration specs pass
- [ ] All controller specs pass
- [ ] Vue components render in inbox settings
- [ ] Vitest frontend specs pass
- [ ] `OVERLAY.md` entry written documenting this feature
