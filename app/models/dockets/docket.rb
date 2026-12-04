module Dockets
  class Docket < ApplicationRecord
    has_many :docket_claims
    belongs_to :retired_into, class_name: "Docket", optional: true

    scope :closing_on, ->(date) { where("(plan_closes_at AT TIME ZONE 'America/New_York')::date = ?", date) }

    def links
      docket_claims.eager_load(:claim).order("claims.source_id")
    end

    def composite?
      key.include?(":")
    end

    def retired?
      status == "retired"
    end

    def claim_from(source, now:)
      usable = docket_claims.reject(&:set_aside_reason).map(&:claim).select { |claim| claim.source == source }
      usable.select { |claim| claim.closes_at > now }.min_by(&:closes_at) || usable.max_by(&:closes_at)
    end

    def awaiting_numbers
      claims = docket_claims.map(&:claim)
      cited = claims.select { |claim| claim.source == "regulations_gov" }.filter_map(&:fr_document_number)
      (cited - claims.select { |claim| claim.source == "federal_register" }.map(&:source_id)).uniq.sort
    end
  end
end
