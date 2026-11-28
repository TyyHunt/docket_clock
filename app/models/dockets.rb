module Dockets
  def self.apply(fetch, claim_data)
    Apply.new(fetch, claim_data).call
  end
end
