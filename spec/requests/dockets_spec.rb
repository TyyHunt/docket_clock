require "rails_helper"

RSpec.describe "Docket page", type: :request do
  before { travel_to(Time.utc(2026, 11, 28, 23)) }

  let(:printed) { "2026-12-15\nno later than 5 p.m. Eastern Standard Time on December 15, 2026." }

  def docket(key)
    Dockets::Docket.find_by!(key: key)
  end

  def page_for(key)
    get "/dockets/#{docket(key).id}"
    Capybara.string(response.body)
  end

  def rows(page)
    page.all("#why_this_date tbody tr").map { |tr| tr.all("th, td").map { |cell| cell.text.squish } }
  end

  it "explains the plan with its rule, and lists every claim with its published value, link, rule and fetch" do
    rg = read(regulations_gov("CMS-2026-3533-0002", "CMS-2026-3533", Time.utc(2026, 12, 16, 4, 59, 59), fr_document_number: "2026-21420"))
    fr = read(federal_register("2026-21420", Time.utc(2026, 12, 15, 22), closes_raw: printed))

    page = page_for("CMS-2026-3533")

    expect(page.find("#why_this_date h2[tabindex='-1']").text).to eq("Why this date: CMS-2026-3533")
    expect(page.find("#why_this_date [data-plan]").text.squish).to eq("Plan against Dec 15, 2026, 5:00 p.m. Eastern. ◐ Hour differs")
    expect(page.find("#why_this_date [data-rule]").text.squish).to eq("D6: both websites give the same day at different hours, so the earlier hour wins.")
    expect(rows(page)).to eq([
      [ "2026-21420", "Federal Register", "Dec 15, 2026, 5:00 p.m.", printed.squish, "Federal Register number", "Used", "Fetch #{fr.id}" ],
      [ "CMS-2026-3533-0002", "Regulations.gov", "Dec 15, 2026, 11:59:59 p.m.", "2026-12-16T04:59:59Z", "Regulations.gov docket", "Used", "Fetch #{rg.id}" ]
    ])
    expect(page.find("#why_this_date")).to have_css("a[href='/fetches/#{fr.id}'][data-turbo-frame=_top]", text: "Fetch #{fr.id}")
  end

  it "names the rule that set a claim aside, and says when a printed time was not read" do
    read(
      regulations_gov("FDA-2026-D-11783-0009", "FDA-2026-D-11783", Time.utc(2026, 10, 29, 3, 59, 59), agency: "FDA", starts_at: Time.utc(2026, 11, 27, 5)),
      regulations_gov("FDA-2026-D-11783-0002", "FDA-2026-D-11783", Time.utc(2026, 12, 29, 4, 59, 59), agency: "FDA", fr_document_number: "2026-21954")
    )
    read(federal_register("2026-21954", Time.utc(2026, 12, 29, 4, 59, 59), precision: "day", agency: "FDA", closes_note: "time_not_read"))

    page = page_for("FDA-2026-D-11783")

    expect(rows(page).map { |row| [ row[0], row[2], row[5] ] }).to eq([
      [ "2026-21954", "Dec 28, 2026, end of day A time is printed but was not read", "Used" ],
      [ "FDA-2026-D-11783-0002", "Dec 28, 2026, 11:59:59 p.m.", "Used" ],
      [ "FDA-2026-D-11783-0009", "Oct 28, 2026, 11:59:59 p.m.", "S5: ends before it starts" ]
    ])
    expect(page.find("#why_this_date [data-rule]").text).to eq("D5: both websites give the same instant.")
  end

  it "says when there is no date to plan against" do
    read(regulations_gov("CMS-2026-3533-0002", "CMS-2026-3533", Time.utc(2026, 12, 16, 4, 59, 59), closes_at: nil, closes_precision: nil, closes_raw: nil))

    page = page_for("CMS-2026-3533")

    expect(page.find("#why_this_date [data-plan]").text.squish).to eq("No date to plan against. ○ No date")
    expect(page.find("#why_this_date [data-rule]").text).to eq("D1: no claim gives a usable closing time.")
    expect(rows(page).first.values_at(2, 3, 5)).to eq([ "None", "", "S4: no end date given" ])
  end

  it "names the docket a retired catch-all docket was merged into" do
    read(regulations_gov("CMS_FRDOC_0001-0001", "CMS_FRDOC_0001", Time.utc(2026, 12, 16, 4, 59, 59), fr_document_number: "2026-21420"))
    read(regulations_gov("CMS-2026-3533-0002", "CMS-2026-3533", Time.utc(2026, 12, 16, 4, 59, 59), fr_document_number: "2026-21420"))

    page = page_for("CMS_FRDOC_0001:2026-21420")

    expect(page.find("#why_this_date [data-plan]").text.squish).to eq("Retired into CMS-2026-3533, which holds its claims now.")
    expect(page).to have_link("CMS-2026-3533", href: "/dockets/#{docket("CMS-2026-3533").id}")
    expect(page.all("#events li").last.text.squish).to eq("Nov 28, 2026, 6:00 p.m.: retired, Retired, plan None")
  end

  it "lists the docket's events and the fetches behind its claims" do
    read(regulations_gov("CMS-2026-3533-0002", "CMS-2026-3533", Time.utc(2026, 12, 16, 4, 59, 59)))
    travel_to(Time.utc(2026, 11, 29, 2))
    second = read(regulations_gov("CMS-2026-3533-0002", "CMS-2026-3533", Time.utc(2026, 12, 23, 4, 59, 59), provider_modified_at: Time.utc(2026, 11, 29, 1)))

    page = page_for("CMS-2026-3533")

    expect(page.all("#events li").map { |item| item.text.squish }).to eq([
      "Nov 28, 2026, 6:00 p.m.: opened, One source, plan Dec 15, 2026, 11:59:59 p.m.",
      "Nov 28, 2026, 9:00 p.m.: deadline changed, One source, plan Dec 22, 2026, 11:59:59 p.m."
    ])
    expect(page.all("#fetches li").map { |item| item.text.squish }).to eq([ "Fetch #{second.id}: Regulations.gov window, read Nov 28, 2026, 9:00 p.m., ok" ])
    expect(page.find("#fetches")).to have_link("Fetch #{second.id}", href: "/fetches/#{second.id}")
  end

  it "reads the fetches' columns it shows, not their bodies" do
    read(regulations_gov("CMS-2026-3533-0002", "CMS-2026-3533", Time.utc(2026, 12, 16, 4, 59, 59)))
    queries = []
    collect = ->(*, payload) { queries << payload[:sql] }

    ActiveSupport::Notifications.subscribed(collect, "sql.active_record") { page_for("CMS-2026-3533") }

    expect(queries.grep(/FROM "fetches"/)).to contain_exactly(satisfy { |sql| !sql.include?('"fetches".*') && !sql.include?("body") })
  end

  it "answers 404 for a docket that does not exist" do
    get "/dockets/0"

    expect(response).to have_http_status(:not_found)
  end
end
