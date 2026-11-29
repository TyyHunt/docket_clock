module Dockets
  class DocketClaim < ApplicationRecord
    belongs_to :claim
  end
end
