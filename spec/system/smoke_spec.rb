require "rails_helper"

RSpec.describe "Home page", type: :system do
  it "shows the app name" do
    visit "/"

    expect(page).to have_css("h1", text: "Docket Clock")
  end

  it "applies the Tailwind stylesheet" do
    visit "/"

    expect(page.evaluate_script("getComputedStyle(document.querySelector('h1')).fontSize")).to eq("24px")
  end
end
