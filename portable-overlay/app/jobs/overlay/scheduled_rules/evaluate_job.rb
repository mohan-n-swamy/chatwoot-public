# frozen_string_literal: true

module Overlay
  module ScheduledRules
    class EvaluateJob < ApplicationJob
      queue_as :low

      def perform
        Overlay::ScheduledRules::EvaluateService.new.perform
      end
    end
  end
end
