require "rails_helper"

RSpec.describe "Signing in", type: :request do
  fixtures :users

  it "signs in with an email address and password, and signs out" do
    post "/session", params: { email_address: "demo@example.com", password: "correct horse battery staple" }

    expect(response).to redirect_to("/")
    expect(cookies[:session_id]).to be_present

    delete "/session"

    expect(response).to redirect_to("/session/new")
    expect(cookies[:session_id]).to be_blank
  end

  it "labels every field on the sign-in and password pages" do
    get "/session/new"
    expect(Capybara.string(response.body)).to have_field("Email address").and have_field("Password")

    get "/passwords/new"
    expect(Capybara.string(response.body)).to have_field("Email address")
  end

  it "refuses a wrong password" do
    post "/session", params: { email_address: "demo@example.com", password: "wrong" }

    expect(response).to redirect_to("/session/new")
    expect(cookies[:session_id]).to be_blank
  end

  it "keeps the board and a docket page readable signed out" do
    travel_to(Time.utc(2026, 11, 28, 23))
    read(regulations_gov("CMS-2026-3533-0002", "CMS-2026-3533", Time.utc(2026, 12, 16, 4, 59, 59)))

    get "/"
    expect(response).to have_http_status(:ok)

    get "/dockets/#{Dockets::Docket.find_by!(key: "CMS-2026-3533").id}"
    expect(response).to have_http_status(:ok)
  end

  it "seeds one demo user and offers no sign-up" do
    User.delete_all
    Rails.application.load_seed

    expect(User.pluck(:email_address)).to eq([ "demo@example.com" ])
    expect { Rails.application.routes.recognize_path("/users/new") }.to raise_error(ActionController::RoutingError)
  end
end
