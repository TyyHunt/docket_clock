require "rails_helper"

RSpec.describe "Board", type: :system do
  before { travel_to(Time.utc(2026, 11, 28, 23)) }

  it "filters with the keyboard alone, and choosing a status submits nothing until Apply" do
    read(regulations_gov("CMS-2026-3700-0001", "CMS-2026-3700", Time.utc(2026, 12, 16, 4, 59, 59), fr_document_number: "2026-21402"))
    read(regulations_gov("CMS-2026-3533-0002", "CMS-2026-3533", Time.utc(2026, 12, 20, 4, 59, 59)))
    read(federal_register("2026-21402", Time.utc(2026, 12, 2, 22)))
    visit "/"
    expect(page).to have_css("tbody tr", count: 2)

    tab_to("status")
    press("c")

    expect(page).to have_select("Status", selected: "Conflict")
    expect(page).to have_current_path("/")
    expect(page).to have_css("tbody tr", count: 2)

    tab_to("Apply")
    press(:enter)

    expect(page).to have_css("tbody tr", count: 1)
    expect(page).to have_css("tbody tr", text: "CMS-2026-3700")
    expect(page).to have_current_path("/?agency=&status=conflict&q=")
    expect(page).to have_css("[role=status]", exact_text: "1 docket shown")
  end

  it "filters on what is typed in Search after a pause, and announces the count" do
    read(regulations_gov("CMS-2026-3700-0001", "CMS-2026-3700", Time.utc(2026, 12, 16, 4, 59, 59), title: "Medicaid Program; Notice"))
    read(regulations_gov("CMS-2026-3533-0002", "CMS-2026-3533", Time.utc(2026, 12, 20, 4, 59, 59)))
    visit "/"

    tab_to("q")
    press("medicaid")

    expect(page).to have_css("tbody tr", count: 1)
    expect(page).to have_css("[role=status]", exact_text: "1 docket shown")
    expect(page).to have_current_path("/?agency=&status=&q=medicaid")
  end
end
