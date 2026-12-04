module Dockets
  APPLY_LOCK_KEY = 2664015410
  CATCH_ALL = /_FRDOC_\d{4}\z/
  AGENCIES = Rails.application.config_for(:agencies).keys.map(&:to_s).freeze

  def self.apply(fetch, claim_data)
    Apply.new.call(fetch, claim_data)
  end

  def self.replan
    Apply.new.replan
  end

  def self.close_passed
    Apply.new.close_passed
  end

  def self.sweep_done(docket_key, seen)
    Apply.new.sweep_done(docket_key, seen)
  end

  def self.window_done(seen)
    Apply.new.window_done(seen)
  end

  def self.missing_fr_numbers
    open = DocketClaim.where(docket_id: Docket.where.not(status: %w[closed retired]).select(:id))
    Claim.where(source: "regulations_gov", id: open.select(:claim_id))
         .where.not(fr_document_number: Claim.where(source: "federal_register").select(:source_id))
         .distinct.pluck(:fr_document_number).sort
  end

  def self.sweepable
    Docket.where.not(status: %w[closed retired]).order(:key).reject(&:composite?).map(&:key)
  end

  def self.board(agency: nil, status: nil, query: nil)
    Board.new(agency: agency, status: status, query: query, now: Clock.now)
  end
end
