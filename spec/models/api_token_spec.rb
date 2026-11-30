require "rails_helper"

RSpec.describe ApiToken do
  fixtures :users

  it "finds an active token by the digest of its secret" do
    token, secret = described_class.issue(user: users(:demo), name: "Consumer")

    expect(token).to be_persisted
    expect(described_class.authenticate(secret)).to eq(token)
  end

  it "finds no revoked token and no unknown secret" do
    token, secret = described_class.issue(user: users(:demo), name: "Consumer")
    token.update!(revoked_at: Time.utc(2026, 11, 28, 23))

    expect(described_class.authenticate(secret)).to be_nil
    expect(described_class.authenticate("not-a-token")).to be_nil
  end
end
