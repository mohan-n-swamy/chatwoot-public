# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Overlay::AutoAssignment::CapacityAwareHandler do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }

  let(:agent_a) { create(:user, account: account) }
  let(:agent_b) { create(:user, account: account) }

  let!(:member_a) { create(:inbox_member, inbox: inbox, user: agent_a, max_open_conversations: 10) }
  let!(:member_b) { create(:inbox_member, inbox: inbox, user: agent_b, max_open_conversations: 10) }

  subject(:handler) { described_class.new(inbox: inbox) }

  before do
    # Stub all agents as online by default
    allow(OnlineStatusTracker).to receive(:get_status).and_return('online')
  end

  describe '#find_available_agent' do
    context 'when agents have different loads' do
      before do
        create_list(:conversation, 3, inbox: inbox, assignee: agent_a, account: account, status: :open)
        create_list(:conversation, 7, inbox: inbox, assignee: agent_b, account: account, status: :open)
      end

      it 'picks the agent with the lowest current load' do
        expect(handler.find_available_agent).to eq(agent_a)
      end
    end

    context 'when an agent is offline' do
      before do
        allow(OnlineStatusTracker).to receive(:get_status)
          .with(account.id, agent_a.id).and_return('offline')
        # agent_b is online with 0 load
      end

      it 'skips offline agents' do
        expect(handler.find_available_agent).to eq(agent_b)
      end

      it 'does not assign to the offline agent even if they have zero load' do
        expect(handler.find_available_agent).not_to eq(agent_a)
      end
    end

    context 'when all agents are at capacity' do
      before do
        create_list(:conversation, 10, inbox: inbox, assignee: agent_a, account: account, status: :open)
        create_list(:conversation, 10, inbox: inbox, assignee: agent_b, account: account, status: :open)
      end

      it 'returns nil' do
        expect(handler.find_available_agent).to be_nil
      end
    end

    context 'when inbox has no members' do
      let(:empty_inbox) { create(:inbox, account: account) }
      subject(:handler) { described_class.new(inbox: empty_inbox) }

      it 'returns nil' do
        expect(handler.find_available_agent).to be_nil
      end
    end

    context 'when resolved/snoozed conversations exist' do
      before do
        # Agent A: 3 open + 5 resolved + 2 snoozed = only 3 count toward load
        create_list(:conversation, 3, inbox: inbox, assignee: agent_a, account: account, status: :open)
        create_list(:conversation, 5, inbox: inbox, assignee: agent_a, account: account, status: :resolved)
        create_list(:conversation, 2, inbox: inbox, assignee: agent_a, account: account, status: :snoozed)
        # Agent B: 5 open
        create_list(:conversation, 5, inbox: inbox, assignee: agent_b, account: account, status: :open)
      end

      it 'ignores resolved/snoozed conversations in load count' do
        expect(handler.find_available_agent).to eq(agent_a) # 3 open < 5 open
      end
    end

    context 'tie-breaking by inbox_member id' do
      before do
        # Both agents have the same load (0 open conversations)
        # member_a was created first, so has the lower id
      end

      it 'picks the member with the lower id (deterministic)' do
        expect(handler.find_available_agent).to eq(agent_a)
      end
    end

    context 'when agent is busy (not offline)' do
      before do
        allow(OnlineStatusTracker).to receive(:get_status)
          .with(account.id, agent_a.id).and_return('busy')
        allow(OnlineStatusTracker).to receive(:get_status)
          .with(account.id, agent_b.id).and_return('online')
      end

      it 'includes busy agents in assignment pool' do
        # Both available, tie-break by id
        expect(handler.find_available_agent).to eq(agent_a)
      end
    end

    context 'when a single agent is available' do
      before do
        create_list(:conversation, 10, inbox: inbox, assignee: agent_a, account: account, status: :open)
        # agent_a at capacity, agent_b has 0 load
      end

      it 'assigns to the only available agent' do
        expect(handler.find_available_agent).to eq(agent_b)
      end
    end
  end

  describe '#capacity_report' do
    before do
      create_list(:conversation, 3, inbox: inbox, assignee: agent_a, account: account, status: :open)
      create_list(:conversation, 7, inbox: inbox, assignee: agent_b, account: account, status: :open)
    end

    it 'returns accurate data for all agents' do
      report = handler.capacity_report

      expect(report.length).to eq(2)

      report_a = report.find { |r| r[:user_id] == agent_a.id }
      expect(report_a[:user_name]).to eq(agent_a.name)
      expect(report_a[:max_capacity]).to eq(10)
      expect(report_a[:current_open]).to eq(3)
      expect(report_a[:available]).to eq(7)
      expect(report_a[:at_capacity]).to be false
      expect(report_a[:online]).to be true

      report_b = report.find { |r| r[:user_id] == agent_b.id }
      expect(report_b[:current_open]).to eq(7)
      expect(report_b[:available]).to eq(3)
      expect(report_b[:at_capacity]).to be false
    end
  end
end
