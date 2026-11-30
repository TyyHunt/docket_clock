require "rails_helper"

RSpec.describe "Board", type: :system do
  before { travel_to(Time.utc(2026, 11, 28, 23)) }

  def read(*claims)
    fetch = Sources::Fetch.create!(source: claims.first.source, mode: "window", request_key: "/#{SecureRandom.hex(4)}", status: "ok", body: "{}", body_sha256: Digest::SHA256.hexdigest("{}"), fetched_at: Time.current)
    Dockets.apply(fetch, claims)
  end

  def claim(source, id, closes_at, docket: nil, number: nil)
    Dockets::ClaimData.new(
      source: source, source_id: id, agency: "CMS", rg_docket_id: docket, fr_document_number: number,
      title: "Medicare Program; Proposed Rule", document_type: "Proposed Rule", subtype: nil, starts_at: nil,
      closes_at: closes_at, closes_precision: "instant", closes_raw: closes_at.iso8601, closes_note: nil, withdrawn: false, provider_modified_at: nil
    )
  end

  def focused
    page.evaluate_script("document.activeElement.id || document.activeElement.value")
  end

  def press(key)
    page.driver.browser.action.send_keys(key).perform
  end

  def tab_to(target)
    20.times do
      break if focused == target

      press(:tab)
    end
    expect(focused).to eq(target)
  end

  it "filters with the keyboard alone, and choosing a status submits nothing until Apply" do
    read(claim("regulations_gov", "CMS-2026-3700-0001", Time.utc(2026, 12, 16, 4, 59, 59), docket: "CMS-2026-3700", number: "2026-21402"))
    read(claim("regulations_gov", "CMS-2026-3533-0002", Time.utc(2026, 12, 20, 4, 59, 59), docket: "CMS-2026-3533"))
    read(claim("federal_register", "2026-21402", Time.utc(2026, 12, 2, 22), number: "2026-21402"))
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
  end
end
