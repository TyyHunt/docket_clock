module Dockets
  APPLY_LOCK_KEY = 2664015410
  CATCH_ALL = /_FRDOC_\d{4}\z/

  def self.apply(fetch, claim_data)
    Apply.new(fetch, claim_data).call
  end
end
