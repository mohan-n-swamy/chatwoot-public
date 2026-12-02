# frozen_string_literal: true

module Overlay
  class SlaEvent < ApplicationRecord
    self.table_name = 'overlay_sla_events'

    belongs_to :applied_sla, class_name: 'Overlay::AppliedSla'
    belongs_to :account

    enum event_type: {
      frt_met: 0, frt_breached: 1,
      nrt_met: 2, nrt_breached: 3,
      rt_met: 4, rt_breached: 5,
      paused: 6, resumed: 7
    }
  end
end
