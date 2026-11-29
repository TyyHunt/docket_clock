module Dockets
  class Docket < ApplicationRecord
    has_many :docket_claims
  end
end
