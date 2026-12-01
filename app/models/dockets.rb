module Dockets
  APPLY_LOCK_KEY = 2664015410
  CATCH_ALL = /_FRDOC_\d{4}\z/

  def self.apply(fetch, claim_data)
    Apply.new(fetch, claim_data).call
  end

  def self.replan
    Apply.new(nil, []).replan
  end

  def self.board(agency: nil, status: nil, query: nil)
    Board.new(agency: agency, status: status, query: query, now: Clock.now)
  end
end
