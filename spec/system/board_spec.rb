require "rails_helper"

RSpec.describe "Board", type: :system do
  before { travel_to(Time.utc(2026, 11, 28, 23)) }

  def count_fetches
    page.execute_script("window.fetches = 0; addEventListener('turbo:before-fetch-request', () => window.fetches++)")
  end

  it "filters with the keyboard alone, and choosing an agency or status submits nothing until Apply" do
    read(regulations_gov("CMS-2026-3700-0001", "CMS-2026-3700", Time.utc(2026, 12, 16, 4, 59, 59), fr_document_number: "2026-21402"))
    read(regulations_gov("CMS-2026-3533-0002", "CMS-2026-3533", Time.utc(2026, 12, 20, 4, 59, 59)))
    read(federal_register("2026-21402", Time.utc(2026, 12, 2, 22)))
    visit "/"
    expect(page).to have_css("tbody tr", count: 2)
    count_fetches

    tab_to("agency")
    press("c")
    tab_to("status")
    press("c")
    page.evaluate_async_script("setTimeout(arguments[0], 500)")

    expect(page.evaluate_script("window.fetches")).to eq(0)
    expect(page).to have_select("Agency", selected: "CMS")
    expect(page).to have_select("Status", selected: "Conflict")
    expect(page).to have_current_path("/")

    tab_to("Apply")
    press(:enter)

    expect(page).to have_css("tbody tr", count: 1)
    expect(page).to have_css("tbody tr", text: "CMS-2026-3700")
    expect(page).to have_current_path("/?agency=CMS&status=conflict&q=")
    expect(page).to have_css("[role=status]", exact_text: "1 docket shown")
    expect(page.evaluate_script("window.fetches")).to eq(1)
  end

  it "filters on what is typed in Search with one request, and announces the count" do
    read(regulations_gov("CMS-2026-3700-0001", "CMS-2026-3700", Time.utc(2026, 12, 16, 4, 59, 59), title: "Medicaid Program; Notice"))
    read(regulations_gov("CMS-2026-3533-0002", "CMS-2026-3533", Time.utc(2026, 12, 20, 4, 59, 59)))
    visit "/"
    count_fetches

    tab_to("q")
    press("medicaid")

    expect(page).to have_css("tbody tr", count: 1)
    expect(page).to have_css("[role=status]", exact_text: "1 docket shown")
    expect(page).to have_current_path("/?agency=&status=&q=medicaid")
    expect(page.evaluate_script("window.fetches")).to eq(1)
  end

  it "clears the filters in the form as well as on the board" do
    read(regulations_gov("CMS-2026-3533-0002", "CMS-2026-3533", Time.utc(2026, 12, 16, 4, 59, 59)))
    visit "/?agency=FDA&status=conflict&q="
    expect(page).to have_text("No dockets match these filters.")

    click_link "Clear filters"

    expect(page).to have_css("tbody tr", count: 1)
    expect(page).to have_current_path("/")
    expect(page).to have_select("Agency", selected: "All agencies")
    expect(page).to have_select("Status", selected: "All statuses")
  end
end
