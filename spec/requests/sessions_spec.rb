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

  it "seeds no one outside development and test" do
    User.delete_all
    allow(Rails).to receive(:env).and_return(ActiveSupport::EnvironmentInquirer.new("production"))

    Rails.application.load_seed

    expect(User.count).to eq(0)
  end

  describe "password reset" do
    include ActiveJob::TestHelper

    it "mails a reset link to a known address, and answers an unknown one the same way" do
      post "/passwords", params: { email_address: "nobody@example.com" }
      expect(response).to redirect_to("/session/new")
      expect(enqueued_jobs).to be_empty

      post "/passwords", params: { email_address: "demo@example.com" }
      expect(response).to redirect_to("/session/new")
      expect(flash[:notice]).to eq("Password reset instructions sent (if user with that email address exists).")
      perform_enqueued_jobs

      expect(ActionMailer::Base.deliveries.sole.to).to eq([ "demo@example.com" ])
    end

    it "sets a new password from the link, and signs out every session" do
      post "/session", params: { email_address: "demo@example.com", password: "correct horse battery staple" }
      user = users(:demo)

      put "/passwords/#{user.password_reset_token}", params: { password: "a new long passphrase", password_confirmation: "a new long passphrase" }

      expect(response).to redirect_to("/session/new")
      expect(user.reload.authenticate("a new long passphrase")).to eq(user)
      expect(user.sessions).to be_empty
    end

    it "keeps the password when the confirmation differs" do
      user = users(:demo)
      token = user.password_reset_token

      put "/passwords/#{token}", params: { password: "a new long passphrase", password_confirmation: "something else" }

      expect(response).to redirect_to("/passwords/#{token}/edit")
      expect(user.reload.authenticate("correct horse battery staple")).to eq(user)
    end

    it "refuses a link that is invalid or has expired" do
      get "/passwords/not-a-token/edit"

      expect(response).to redirect_to("/passwords/new")
      expect(flash[:alert]).to eq("Password reset link is invalid or has expired.")
    end
  end
end
