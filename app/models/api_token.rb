class ApiToken < ApplicationRecord
  belongs_to :user

  validates :name, presence: true

  def self.issue(user:, name:)
    secret = SecureRandom.urlsafe_base64(32)
    [ create!(user: user, name: name, token_digest: digest(secret), created_at: Dockets::Clock.now), secret ]
  end

  def self.authenticate(secret)
    find_by(token_digest: digest(secret), revoked_at: nil)
  end

  def self.digest(secret)
    Digest::SHA256.hexdigest(secret)
  end

  private_class_method :digest
end
