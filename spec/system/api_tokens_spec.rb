require "rails_helper"

RSpec.describe "API tokens", type: :system do
  fixtures :users

  it "shows a new token once, from the form Turbo submits" do
    visit "/session/new"
    fill_in "Email address", with: "demo@example.com"
    fill_in "Password", with: "correct horse battery staple"
    click_button "Sign in"
    expect(page).to have_css("h1", text: "Docket Clock")
    visit "/api_tokens"

    fill_in "Name", with: "Spreadsheet"
    click_button "Create token"

    expect(page).to have_css("h1", text: "Your new token: Spreadsheet")
    expect(page.find("[data-token]").text).to match(/\A\S{20,}\z/)
  end
end
