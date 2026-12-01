module Dockets
  APPLY_LOCK_KEY = 2664015410
  CATCH_ALL = /_FRDOC_\d{4}\z/
  FR_NUMBER = /\A[A-Za-z0-9-]+\z/

  def self.apply(fetch, claim_data)
    Apply.new(fetch, claim_data).call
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
    cited = Claim.where(source: "regulations_gov", id: open.select(:claim_id)).where.not(fr_document_number: nil).distinct.pluck(:fr_document_number).grep(FR_NUMBER)
    (cited - Claim.where(source: "federal_register", source_id: cited).pluck(:source_id)).sort
  end

  def self.sweepable
    Docket.where.not(status: %w[closed retired]).order(:key).reject(&:composite?).map(&:key)
  end

  def self.board(agency: nil, status: nil, query: nil)
    Board.new(agency: agency, status: status, query: query, now: Clock.now)
  end
end
