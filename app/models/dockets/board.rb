module Dockets
  class Board
    STATUSES = %w[conflict hour_differs agreed single_source no_date closed].freeze

    attr_reader :now

    def initialize(agency:, status:, query:, now:)
      @now = now
      @agency = agency
      @dockets = Docket.where.not(status: "retired")
      @dockets = @dockets.where(agency: agency) if agency
      @dockets = @dockets.where(status: status) if status
      @dockets = @dockets.where("key ILIKE :text OR title ILIKE :text", text: "%#{Docket.sanitize_sql_like(query)}%") if query
    end

    def dockets
      @dockets.includes(docket_claims: :claim).order(Arel.sql("dockets.status = 'closed'"), :plan_closes_at, :key)
    end

    def closing_today
      @dockets.where("plan_closes_at > ?", now).closing_on(now.in_time_zone("America/New_York").to_date).count
    end

    def count(status)
      @dockets.where(status: status).count
    end

    def set_aside
      DocketClaim.where(docket_id: @dockets.select(:id)).where.not(set_aside_reason: nil).distinct.count(:claim_id)
    end

    def awaiting
      claims = Claim.where(source: "federal_register").where.not(id: DocketClaim.select(:claim_id)).where("closes_at > ?", now)
      claims = claims.where(agency: @agency) if @agency
      claims.order(:closes_at, :source_id)
    end

    def empty?
      !Docket.where.not(status: "retired").exists?
    end
  end
end
