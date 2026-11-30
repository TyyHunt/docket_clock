require "rails_helper"

RSpec.describe "Board", type: :request do
  before { travel_to(Time.utc(2026, 11, 28, 23)) }

  def read(*claims, source: "regulations_gov")
    fetch = Sources::Fetch.create!(source: source, mode: "window", request_key: "/#{SecureRandom.hex(4)}", status: "ok", body: "{}", body_sha256: Digest::SHA256.hexdigest("{}"), fetched_at: Time.current)
    Dockets.apply(fetch, claims)
  end

  def regulations_gov(id, docket, closes_at, **changes)
    Dockets::ClaimData.new(
      source: "regulations_gov", source_id: id, agency: "CMS", rg_docket_id: docket, fr_document_number: nil,
      title: "Medicare Program; Proposed Rule", document_type: "Proposed Rule", subtype: nil, starts_at: nil,
      closes_at: closes_at, closes_precision: "instant", closes_raw: closes_at.iso8601, closes_note: nil, withdrawn: false, provider_modified_at: nil
    ).with(**changes)
  end

  def federal_register(number, closes_at, precision: "instant")
    Dockets::ClaimData.new(
      source: "federal_register", source_id: number, agency: "CMS", rg_docket_id: nil, fr_document_number: number,
      title: "Medicare Program; Proposed Rule", document_type: "Proposed Rule", subtype: nil, starts_at: nil,
      closes_at: closes_at, closes_precision: precision, closes_raw: closes_at.to_date.iso8601, closes_note: nil, withdrawn: false, provider_modified_at: nil
    )
  end

  def fetch(source, status, at)
    body = { "ok" => "{}", "unchanged" => nil, "failed" => nil, "rate_limited" => nil }.fetch(status)
    Sources::Fetch.create!(source: source, mode: "window", request_key: "/#{SecureRandom.hex(4)}", status: status, body: body, body_sha256: body && Digest::SHA256.hexdigest(body), fetched_at: at)
  end

  def board(params = {})
    get "/", params: params
    Capybara.string(response.body)
  end

  def row(page, key)
    page.find("tbody tr", text: key).all("th, td").map { |cell| cell.text.squish }
  end

  it "says there are no dockets before the first read" do
    expect(board).to have_text("No dockets yet. They appear after the first sync reads both websites.")
    expect(board).to have_no_css("table")
  end

  it "lists a docket with its plan in Eastern time, both websites' values and its status in words" do
    read(regulations_gov("CMS-2026-3533-0002", "CMS-2026-3533", Time.utc(2026, 12, 16, 4, 59, 59), fr_document_number: "2026-21420"))
    read(federal_register("2026-21420", Time.utc(2026, 12, 15, 22)), source: "federal_register")

    expect(row(board, "CMS-2026-3533")).to eq([
      "Dec 15, 2026, 5:00 p.m.",
      "CMS-2026-3533 Medicare Program; Proposed Rule",
      "Dec 15, 2026, 5:00 p.m.",
      "Dec 15, 2026, 11:59:59 p.m.",
      "◐ Hour differs"
    ])
  end

  it "shows a day-precision value as the end of its day, and a missing value as none" do
    read(federal_register("2026-21954", Time.utc(2026, 12, 16, 4, 59, 59), precision: "day"), source: "federal_register")
    read(regulations_gov("CMS-2026-3700-0001", "CMS-2026-3700", Time.utc(2026, 12, 16, 4, 59, 59), fr_document_number: "2026-21954"))
    read(regulations_gov("CMS-2026-3701-0001", "CMS-2026-3701", Time.utc(2026, 12, 20, 4, 59, 59)))

    page = board

    expect(row(page, "CMS-2026-3700")[2]).to eq("Dec 15, 2026, end of day")
    expect(row(page, "CMS-2026-3701")[2..]).to eq([ "None", "Dec 19, 2026, 11:59:59 p.m.", "● One source" ])
  end

  it "shows each website's next closing time, or its last one once all have passed" do
    read(
      regulations_gov("FDA-2026-D-11783-0001", "FDA-2026-D-11783", Time.utc(2026, 11, 28, 4, 59, 59)),
      regulations_gov("FDA-2026-D-11783-0003", "FDA-2026-D-11783", Time.utc(2026, 12, 30, 4, 59, 59)),
      regulations_gov("FDA-2026-D-11783-0002", "FDA-2026-D-11783", Time.utc(2026, 12, 29, 4, 59, 59)),
      regulations_gov("CMS-2026-3600-0001", "CMS-2026-3600", Time.utc(2026, 11, 20, 4, 59, 59)),
      regulations_gov("CMS-2026-3600-0002", "CMS-2026-3600", Time.utc(2026, 11, 25, 4, 59, 59))
    )

    page = board

    expect(row(page, "FDA-2026-D-11783")[3]).to eq("Dec 28, 2026, 11:59:59 p.m.")
    expect(row(page, "CMS-2026-3600")[3]).to eq("Nov 24, 2026, 11:59:59 p.m.")
  end

  it "orders dockets by plan instant, with dockets that have none last" do
    read(
      regulations_gov("CMS-2026-3702-0001", "CMS-2026-3702", Time.utc(2026, 12, 20, 4, 59, 59)),
      regulations_gov("CMS-2026-3701-0001", "CMS-2026-3701", Time.utc(2026, 12, 16, 4, 59, 59)),
      regulations_gov("CMS-2026-3700-0001", "CMS-2026-3700", Time.utc(2026, 12, 18, 4, 59, 59)).with(closes_at: nil, closes_precision: nil, closes_raw: nil)
    )

    expect(board.all("tbody tr th").map { |cell| cell.text[/CMS-\d+-\d+/] }).to eq(%w[CMS-2026-3701 CMS-2026-3702 CMS-2026-3700])
  end

  it "filters by agency, status and text, and keeps the chosen filters in the form" do
    read(
      regulations_gov("CMS-2026-3533-0002", "CMS-2026-3533", Time.utc(2026, 12, 16, 4, 59, 59)),
      regulations_gov("FDA-2026-D-11783-0002", "FDA-2026-D-11783", Time.utc(2026, 12, 29, 4, 59, 59), agency: "FDA", title: "Guidance for Industry"),
      regulations_gov("CMS-2026-3700-0001", "CMS-2026-3700", Time.utc(2026, 12, 20, 4, 59, 59), title: "Medicaid Program; Notice")
    )

    expect(board(agency: "FDA").all("tbody tr").map { |tr| tr.text[/\w+-2026-[\w-]+/] }).to eq([ "FDA-2026-D-11783" ])
    expect(board(q: "medicaid").all("tbody tr").map { |tr| tr.text[/\w+-2026-\d+/] }).to eq([ "CMS-2026-3700" ])
    expect(board(q: "d-11783").all("tbody tr").map { |tr| tr.text[/\w+-2026-[\w-]+/] }).to eq([ "FDA-2026-D-11783" ])
    expect(board(status: "single_source", agency: "CMS").all("tbody tr").size).to eq(2)

    page = board(agency: "FDA", status: "single_source", q: "guidance")
    expect(page).to have_select("Agency", selected: "FDA")
    expect(page).to have_select("Status", selected: "One source")
    expect(page).to have_field("Search", with: "guidance")
  end

  it "says when no docket matches the filters" do
    read(regulations_gov("CMS-2026-3533-0002", "CMS-2026-3533", Time.utc(2026, 12, 16, 4, 59, 59)))

    page = board(status: "conflict")

    expect(page).to have_text("No dockets match these filters.")
    expect(page).to have_link("Clear filters", href: "/")
  end

  it "counts conflicts, hour differs and set-aside claims in the tiles" do
    read(regulations_gov("CMS-2026-3533-0002", "CMS-2026-3533", Time.utc(2026, 12, 16, 4, 59, 59), fr_document_number: "2026-21420"))
    read(regulations_gov("CMS-2026-3700-0001", "CMS-2026-3700", Time.utc(2026, 12, 16, 4, 59, 59), fr_document_number: "2026-21402"))
    read(regulations_gov("CMS-2026-3700-0002", "CMS-2026-3700", Time.utc(2026, 12, 20, 4, 59, 59), withdrawn: true))
    read(federal_register("2026-21420", Time.utc(2026, 12, 15, 22)), federal_register("2026-21402", Time.utc(2026, 12, 2, 22)), source: "federal_register")

    expect(board.all("dl div").map { |tile| tile.text.squish }).to eq([ "Closing today 0", "Conflicts 1", "Hour differs 1", "Claims set aside 1" ])
  end

  {
    "January, under Eastern Standard Time" => Time.utc(2027, 1, 14, 17),
    "July, under Eastern Daylight Time" => Time.utc(2026, 7, 15, 16)
  }.each do |month, noon|
    it "counts a docket closing at 11:59:59 p.m. Eastern as closing today, and one at midnight as not, in #{month}" do
      travel_to(noon)
      today = noon.in_time_zone("America/New_York")
      read(
        regulations_gov("CMS-2026-3701-0001", "CMS-2026-3701", today.change(hour: 23, min: 59, sec: 59)),
        regulations_gov("CMS-2026-3702-0001", "CMS-2026-3702", today.tomorrow.beginning_of_day),
        regulations_gov("CMS-2026-3703-0001", "CMS-2026-3703", today.change(hour: 9))
      )

      expect(board.find("dl div", text: "Closing today").text.squish).to eq("Closing today 1")
    end
  end

  describe "freshness" do
    before do
      travel_to(Time.utc(2026, 11, 28, 19))
      read(regulations_gov("CMS-2026-3533-0002", "CMS-2026-3533", Time.utc(2026, 12, 16, 4, 59, 59), fr_document_number: "2026-21420"))
      read(federal_register("2026-21420", Time.utc(2026, 12, 15, 22)), source: "federal_register")
      travel_to(Time.utc(2026, 11, 28, 23))
      fetch("regulations_gov", "unchanged", Time.current)
    end

    it "names a website with no good read for over three hours, and keeps its values as of that read" do
      page = board

      expect(page.find("[data-stale]").text.squish).to eq("Federal Register has had no good read for over three hours: its values below are as of Nov 28, 2026, 2:00 p.m. Eastern.")
      expect(row(page, "CMS-2026-3533")[2]).to eq("Dec 15, 2026, 5:00 p.m.")
    end

    it "does not count a failed, rate-limited, malformed or unapplied read as good" do
      fetch("federal_register", "failed", Time.utc(2026, 11, 28, 22, 30))
      fetch("federal_register", "rate_limited", Time.utc(2026, 11, 28, 22, 35))
      fetch("federal_register", "ok", Time.utc(2026, 11, 28, 22, 40))
      fetch("federal_register", "ok", Time.utc(2026, 11, 28, 22, 45)).update!(status: "malformed")

      expect(board).to have_css("[data-stale]", text: "Federal Register")
    end

    it "counts an unchanged read as good, and lists each website's last good read" do
      fetch("federal_register", "unchanged", Time.utc(2026, 11, 28, 22, 30))

      page = board

      expect(page).to have_no_css("[data-stale]")
      expect(page.all("#sources li").map { |item| item.text.squish }).to eq([
        "Federal Register: last good read Nov 28, 2026, 5:30 p.m.",
        "Regulations.gov: last good read Nov 28, 2026, 6:00 p.m."
      ])
    end
  end

  it "says when a website has had no good read yet" do
    read(regulations_gov("CMS-2026-3533-0002", "CMS-2026-3533", Time.utc(2026, 12, 16, 4, 59, 59)))

    page = board

    expect(page.find("[data-stale]").text.squish).to eq("Federal Register has had no good read yet.")
    expect(page.all("#sources li").map { |item| item.text.squish }).to include("Federal Register: no good read yet")
  end

  it "raises no banner on an empty board" do
    fetch("federal_register", "failed", Time.current)

    expect(board).to have_no_css("[data-stale]")
  end

  it "lists open Federal Register claims that no docket holds as awaiting Regulations.gov, by agency" do
    read(regulations_gov("CMS-2026-3533-0002", "CMS-2026-3533", Time.utc(2026, 12, 16, 4, 59, 59), fr_document_number: "2026-21420"))
    read(
      federal_register("2026-21420", Time.utc(2026, 12, 15, 22)),
      federal_register("2026-24021", Time.utc(2026, 12, 22, 22)),
      federal_register("2026-20001", Time.utc(2026, 11, 20, 22)),
      federal_register("2026-24022", Time.utc(2026, 12, 23, 22)).with(agency: "FDA", title: "Food Labeling; Notice"),
      source: "federal_register"
    )

    expect(board.all("#awaiting li").map { |item| item.text.squish }).to eq([
      "2026-24021 Medicare Program; Proposed Rule, closes Dec 22, 2026, 5:00 p.m.",
      "2026-24022 Food Labeling; Notice, closes Dec 23, 2026, 5:00 p.m."
    ])
    expect(board(agency: "FDA").all("#awaiting li").map { |item| item.text[/2026-\d+/] }).to eq([ "2026-24022" ])
  end
end
