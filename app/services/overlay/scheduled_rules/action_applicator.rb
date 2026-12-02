# frozen_string_literal: true

module Overlay
  module ScheduledRules
    class ActionApplicator
      def initialize(conversation, action)
        @conversation = conversation
        @action = action
      end

      def perform
        case @action['action_type']
        when 'assign_team'
          @conversation.update!(team_id: @action['value'].to_i)
        when 'assign_agent'
          agent = @conversation.account.users.find_by(id: @action['value'].to_i)
          @conversation.update!(assignee: agent) if agent
        when 'unassign_agent'
          @conversation.update!(assignee: nil)
        when 'add_label'
          labels = @conversation.label_list + [@action['value']]
          @conversation.update!(label_list: labels.uniq)
        when 'remove_label'
          labels = @conversation.label_list - [@action['value']]
          @conversation.update!(label_list: labels)
        when 'change_status'
          @conversation.update!(status: @action['value'])
        when 'change_priority'
          @conversation.update!(priority: @action['value'])
        when 'send_notification'
          send_notification(@action['value'])
        when 'add_note'
          @conversation.messages.create!(
            message_type: :activity,
            content: @action['value'],
            account_id: @conversation.account_id,
            inbox_id: @conversation.inbox_id
          )
        when 'send_webhook'
          send_webhook(@action['value'])
        end
      end

      private

      def send_notification(config)
        case config['type']
        when 'webhook'
          url = validate_url!(config['url'])
          message = interpolate_message(config['message'])
          HTTParty.post(url, body: { text: message }.to_json,
                        headers: { 'Content-Type' => 'application/json' },
                        timeout: 10)
        end
      end

      def send_webhook(config)
        url = validate_url!(config['url'])
        payload = {
          conversation_id: @conversation.id,
          display_id: @conversation.display_id,
          status: @conversation.status,
          assignee_id: @conversation.assignee_id,
          team_id: @conversation.team_id,
          inbox_id: @conversation.inbox_id,
          last_activity_at: @conversation.last_activity_at&.iso8601,
          labels: @conversation.label_list,
          priority: @conversation.priority,
          rule_name: 'scheduled_rule'
        }
        HTTParty.post(url, body: payload.to_json,
                      headers: { 'Content-Type' => 'application/json' },
                      timeout: 10)
      end

      # SECURITY: Validate webhook URLs -- HTTPS only, no private IPs
      def validate_url!(url)
        uri = URI.parse(url)
        raise "Webhook URL must be HTTPS" unless uri.scheme == 'https'

        resolved = Resolv.getaddress(uri.host)
        ip = IPAddr.new(resolved)
        raise "Webhook URL must not point to private network" if ip.private?

        url
      end

      def interpolate_message(template)
        return '' unless template

        template
          .gsub('{{display_id}}', @conversation.display_id.to_s)
          .gsub('{{status}}', @conversation.status.to_s)
          .gsub('{{assignee}}', @conversation.assignee&.name || 'Unassigned')
          .gsub('{{inbox}}', @conversation.inbox&.name || '')
          .gsub('{{team}}', @conversation.team&.name || 'No team')
          .gsub('{{priority}}', @conversation.priority.to_s)
          .gsub('{{last_activity}}', @conversation.last_activity_at&.iso8601 || '')
      end
    end
  end
end
