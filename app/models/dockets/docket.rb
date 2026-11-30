module Dockets
  class Docket < ApplicationRecord
    has_many :docket_claims

    scope :closing_on, ->(date) { where("(plan_closes_at AT TIME ZONE 'America/New_York')::date = ?", date) }

    def claim_from(source, now:)
      usable = docket_claims.reject(&:set_aside_reason).map(&:claim).select { |claim| claim.source == source }
      usable.select { |claim| claim.closes_at > now }.min_by(&:closes_at) || usable.max_by(&:closes_at)
    end
  end
end
