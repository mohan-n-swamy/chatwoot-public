# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Capacity load simulation', type: :service do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }

  # 5 agents with capacities [5, 10, 15, 10, 5] = 45 total capacity
  let(:agents) { Array.new(5) { create(:user, account: account) } }
  let(:capacities) { [5, 10, 15, 10, 5] }
  let!(:members) do
    agents.each_with_index.map do |agent, i|
      create(:inbox_member, inbox: inbox, user: agent, max_open_conversations: capacities[i])
    end
  end

  before do
    # Stub all agents as online
    allow(OnlineStatusTracker).to receive(:get_status).and_return('online')
  end

  def assign_one
    handler = Overlay::AutoAssignment::CapacityAwareHandler.new(inbox: inbox.reload)
    user = handler.find_available_agent
    return nil unless user

    create(:conversation, inbox: inbox, assignee: user, account: account, status: :open)
    user
  end

  it 'distributes 45 conversations proportionally to capacity without exceeding limits' do
    assigned_users = []

    # Assign 45 conversations sequentially
    45.times do
      user = assign_one
      expect(user).not_to be_nil, "Expected an available agent but got nil after #{assigned_users.count} assignments"
      assigned_users << user
    end

    # Verify no agent exceeds their capacity
    agents.each_with_index do |agent, i|
      count = Conversation.where(inbox: inbox, assignee: agent, status: [:open, :pending]).count
      expect(count).to eq(capacities[i]),
                        "Agent #{i} (cap=#{capacities[i]}) has #{count} conversations"
    end
  end

  it 'returns nil for the 46th conversation when all at capacity' do
    # Fill all 45 slots
    45.times { assign_one }

    handler = Overlay::AutoAssignment::CapacityAwareHandler.new(inbox: inbox.reload)
    expect(handler.find_available_agent).to be_nil
  end

  it 'resumes assignment after resolving conversations' do
    # Fill all 45 slots
    45.times { assign_one }

    # Resolve 5 conversations from agent[2] (cap=15)
    Conversation.where(inbox: inbox, assignee: agents[2], status: :open).limit(5).update_all(status: :resolved)

    # Next assignment should go to agent[2] (they now have 10 open, cap=15)
    handler = Overlay::AutoAssignment::CapacityAwareHandler.new(inbox: inbox.reload)
    agent = handler.find_available_agent
    expect(agent).to eq(agents[2])
  end

  it 'assigns to the lowest-loaded agent during fill-up' do
    # After first 5 assignments, all should go to the agent with
    # the most available capacity relative to their current load.
    # The algorithm always picks the agent with the fewest open conversations
    # who is still below capacity. Early assignments should spread evenly
    # until smaller-capacity agents fill up.
    first_five = Array.new(5) { assign_one }

    # Each agent should have exactly 1 conversation (all started at 0, tie-break by id)
    agents.each do |agent|
      count = Conversation.where(inbox: inbox, assignee: agent, status: [:open, :pending]).count
      expect(count).to eq(1)
    end
  end
end
