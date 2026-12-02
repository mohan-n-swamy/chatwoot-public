# frozen_string_literal: true

module Overlay
  module ScheduledRules
    class EvaluateService
      # Safety limit: max conversations processed per rule per run (see edge case #1 in spec)
      MAX_CONVERSATIONS_PER_RUN = 500

      def perform
        Overlay::ScheduledRule.due_for_evaluation.find_each do |rule|
          evaluate_rule(rule)
        rescue StandardError => e
          Rails.logger.error("ScheduledRule #{rule.id} evaluation failed: #{e.message}")
        end
      end

      private

      def evaluate_rule(rule)
        execution = rule.scheduled_rule_executions.create!(
          account: rule.account,
          started_at: Time.current
        )

        matching = find_matching_conversations(rule)
        acted = apply_actions(rule, matching, execution)

        execution.update!(
          conversations_matched: matching.count,
          conversations_acted: acted,
          finished_at: Time.current
        )

        rule.update!(
          last_evaluated_at: Time.current,
          last_match_count: matching.count
        )
      end

      def find_matching_conversations(rule)
        scope = Conversation.where(account_id: rule.account_id)

        rule.conditions.each do |condition|
          scope = apply_condition(scope, condition)
        end

        scope
      end

      def apply_condition(scope, condition)
        field = condition['field']
        operator = condition['operator']
        value = condition['value']
        unit = condition['unit']

        # SECURITY: Validate field name to prevent SQL injection
        unless Overlay::ScheduledRule::VALID_FIELDS.include?(field) ||
               (field&.start_with?('custom_attributes.') && field.match?(/\Acustom_attributes\.\w+\z/))
          return scope.none
        end

        case operator
        when 'equal_to'
          scope.where(field => value)
        when 'not_equal_to'
          scope.where.not(field => value)
        when 'is_present'
          scope.where.not(field => nil)
        when 'is_not_present'
          scope.where(field => nil)
        when 'contains'
          if field == 'label'
            scope.where("cached_label_list LIKE ?", "%#{sanitize_like(value)}%")
          else
            scope.where("#{quoted_field(field)}::text LIKE ?", "%#{sanitize_like(value)}%")
          end
        when 'not_contains'
          if field == 'label'
            scope.where("cached_label_list NOT LIKE ? OR cached_label_list IS NULL",
                        "%#{sanitize_like(value)}%")
          else
            scope.where("#{quoted_field(field)}::text NOT LIKE ? OR #{quoted_field(field)} IS NULL",
                        "%#{sanitize_like(value)}%")
          end
        when 'older_than'
          scope.where("#{quoted_field(field)} < ?", threshold_time(value, unit))
        when 'newer_than'
          scope.where("#{quoted_field(field)} > ?", threshold_time(value, unit))
        else
          scope
        end
      end

      def threshold_time(value, unit)
        val = value.to_i
        case unit
        when 'minutes' then val.minutes.ago
        when 'hours'   then val.hours.ago
        when 'days'    then val.days.ago
        when 'weeks'   then val.weeks.ago
        else val.hours.ago
        end
      end

      def apply_actions(rule, conversations, execution)
        acted = 0
        errors = []
        processed = 0

        conversations.find_each do |conversation|
          # Safety limit: stop processing if we hit the cap
          if processed >= MAX_CONVERSATIONS_PER_RUN
            Rails.logger.warn(
              "ScheduledRule #{rule.id} hit safety limit of #{MAX_CONVERSATIONS_PER_RUN} conversations. " \
              "Remaining conversations will be processed on next run."
            )
            break
          end

          rule.actions.each do |action|
            ActionApplicator.new(conversation, action).perform
          end
          acted += 1
          processed += 1
        rescue StandardError => e
          errors << { conversation_id: conversation.id, error: e.message }
          processed += 1
        end

        execution.update!(execution_errors: errors) if errors.any?
        acted
      end

      # Prevent SQL injection in LIKE patterns
      def sanitize_like(value)
        value.to_s.gsub('%', '\\%').gsub('_', '\\_')
      end

      # Quote field names to prevent injection
      def quoted_field(field)
        if field.start_with?('custom_attributes.')
          key = field.sub('custom_attributes.', '')
          "custom_attributes->>'#{key.gsub("'", "''")}'"
        else
          ActiveRecord::Base.connection.quote_column_name(field)
        end
      end
    end
  end
end
