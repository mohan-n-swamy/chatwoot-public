# frozen_string_literal: true

module Overlay
  module Sla
    class EvaluateAppliedSlasJob < ApplicationJob
      queue_as :low

      def perform
        Overlay::Sla::EvaluateAppliedSlasService.new.perform
      end
    end
  end
end
