class User < ApplicationRecord
  has_secure_password
  has_many :sessions, dependent: :destroy
  has_many :api_tokens, -> { order(:created_at, :id) }

  normalizes :email_address, with: ->(e) { e.strip.downcase }
end
