require "rails_helper"

RSpec.describe "API tokens", type: :request do
  fixtures :users

  before { post "/session", params: { email_address: "demo@example.com", password: "correct horse battery staple" } }

  def html
    Capybara.string(response.body)
  end

  it "sends a signed-out visitor to sign in" do
    delete "/session"

    get "/api_tokens"

    expect(response).to redirect_to("/session/new")
  end

  it "shows a new token once, uncached, and stores only its SHA-256 digest" do
    post "/api_tokens", params: { api_token: { name: "Consumer on my laptop" } }

    expect(response).to have_http_status(:created)
    expect(response.headers["Cache-Control"]).to eq("no-store")
    expect(html).to have_css('meta[name="turbo-cache-control"][content="no-cache"]', visible: false)
    secret = html.find("[data-token]").text
    expect(secret).to match(/\A[A-Za-z0-9_-]{43}\z/)
    expect(ApiToken.sole).to have_attributes(user: users(:demo), name: "Consumer on my laptop", token_digest: Digest::SHA256.hexdigest(secret))

    get "/api_tokens"

    expect(response.body).not_to include(secret)
  end

  it "lists only the signed-in person's tokens, with when each was last used" do
    travel_to(Time.utc(2026, 11, 28, 23))
    ApiToken.issue(user: users(:demo), name: "Consumer")
    ApiToken.issue(user: users(:demo), name: "Spreadsheet").first.update!(last_used_at: Time.utc(2026, 11, 28, 22))
    ApiToken.issue(user: users(:other), name: "Someone else's")

    get "/api_tokens"

    expect(html.all("tbody tr").map { |row| row.all("th, td").map { |cell| cell.text.squish } }).to eq([
      [ "Consumer", "Nov 28, 2026, 6:00 p.m.", "Never", "Active", "Revoke" ],
      [ "Spreadsheet", "Nov 28, 2026, 6:00 p.m.", "Nov 28, 2026, 5:00 p.m.", "Active", "Revoke" ]
    ])
  end

  it "revokes a token with a button, and keeps it listed as revoked" do
    travel_to(Time.utc(2026, 11, 28, 23))
    token, = ApiToken.issue(user: users(:demo), name: "Consumer")

    delete "/api_tokens/#{token.id}"

    expect(response).to redirect_to("/api_tokens")
    expect(response).to have_http_status(:see_other)
    expect(token.reload.revoked_at).to eq(Time.utc(2026, 11, 28, 23))
    get "/api_tokens"
    expect(html.find("tbody tr").text.squish).to eq("Consumer Nov 28, 2026, 6:00 p.m. Never Revoked Nov 28, 2026, 6:00 p.m.")
  end

  it "keeps the first revocation time when a token is revoked again" do
    travel_to(Time.utc(2026, 11, 28, 23))
    token, = ApiToken.issue(user: users(:demo), name: "Consumer")
    delete "/api_tokens/#{token.id}"
    travel_to(Time.utc(2026, 11, 29, 1))

    delete "/api_tokens/#{token.id}"

    expect(response).to redirect_to("/api_tokens")
    expect(token.reload.revoked_at).to eq(Time.utc(2026, 11, 28, 23))
  end

  it "dates a new token by the app's clock, as it dates use and revocation" do
    Dockets::Setting.upsert({ id: 1, demo_clock: Time.utc(2026, 11, 27, 12) })

    post "/api_tokens", params: { api_token: { name: "Consumer" } }

    expect(ApiToken.sole.created_at).to eq(Time.utc(2026, 11, 27, 12))
  end

  it "cannot revoke another person's token" do
    token, = ApiToken.issue(user: users(:other), name: "Someone else's")

    delete "/api_tokens/#{token.id}"

    expect(response).to have_http_status(:not_found)
    expect(token.reload.revoked_at).to be_nil
  end

  it "refuses a token without a name" do
    post "/api_tokens", params: { api_token: { name: " " } }

    expect(response).to have_http_status(:unprocessable_content)
    expect(html).to have_text("Name can't be blank")
    expect(ApiToken.count).to eq(0)
  end
end
