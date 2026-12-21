require "rails_helper"

RSpec.describe "Sources page", type: :request do
  let(:now) { Time.utc(2026, 11, 28, 23) }

  before { travel_to(now) }

  def fetch(source, status, at, body: nil, **attributes)
    body ||= "{}" if %w[ok malformed regressed].include?(status)
    Sources::Fetch.create!({ source: source, mode: "window", request_key: "/v4/documents?page%5Bnumber%5D=1", status: status, body: body, body_sha256: body && Digest::SHA256.hexdigest(body), fetched_at: at }.merge(attributes))
  end

  def html
    Capybara.string(response.body)
  end

  def rows(table)
    html.all("##{table} tbody tr").map { |row| row.all("th, td").map { |cell| cell.text.squish } }
  end

  it "says when neither website has been read" do
    get "/sources"

    expect(html.all("#freshness li").map { |item| item.text.squish }).to eq([ "Federal Register: no good read yet.", "Regulations.gov: no good read yet." ])
    expect(html).to have_text("No reads in the last 24 hours.")
    expect(html).to have_text("No failed jobs.")
    expect(html).to have_text("No fetches yet.")
  end

  it "gives each website's last good read and when it was last rate limited" do
    fetch("federal_register", "ok", now - 53.minutes, applied_at: now - 53.minutes)
    fetch("regulations_gov", "unchanged", now - 23.minutes)
    fetch("regulations_gov", "rate_limited", now - 83.minutes, http_status: 429)

    get "/sources"

    expect(html.all("#freshness li").map { |item| item.text.squish }).to eq([
      "Federal Register: last good read Nov 28, 2026, 5:07 p.m. Eastern.",
      "Regulations.gov: last good read Nov 28, 2026, 5:37 p.m. Eastern. Last rate limited Nov 28, 2026, 4:37 p.m. Eastern."
    ])
  end

  it "counts each website's reads by status over the 24 hours to the clock" do
    fetch("regulations_gov", "ok", now - 1.hour)
    fetch("regulations_gov", "failed", now - 2.hours, error: "Net::ReadTimeout: Net::ReadTimeout")
    fetch("regulations_gov", "failed", now - 25.hours, error: "Net::ReadTimeout: Net::ReadTimeout")
    fetch("federal_register", "malformed", now - 3.hours)

    get "/sources"

    expect(html.all("#counts thead th").map(&:text)).to eq(%w[Website ok unchanged failed rate_limited malformed regressed])
    expect(rows("counts")).to eq([
      [ "Federal Register", "0", "0", "0", "0", "1", "0" ],
      [ "Regulations.gov", "1", "0", "1", "0", "0", "0" ]
    ])
  end

  it "lists the Federal Register numbers skipped for 24 hours after failing 3 times running" do
    3.times { |hour| fetch("federal_register", "failed", now - (3 - hour).hours, mode: "backfill", request_key: Sources::Requests.backfill([ "2026-24021" ]), http_status: 500) }
    fetch("federal_register", "failed", now - 1.hour, mode: "backfill", request_key: Sources::Requests.backfill([ "2026-22812" ]), http_status: 500)

    get "/sources"

    expect(html.find("#skipped").text.squish).to eq("Skipped for 24 hours after failing 3 times running: 2026-24021.")
  end

  it "lists failed jobs, newest first, with their arguments and error" do
    job = SolidQueue::Job.create!(queue_name: "default", class_name: "SyncJob", arguments: SyncJob.new("regulations_gov", "window").serialize)
    job.failed_with(Sources::Unavailable.new("regulations_gov window had a failed or unapplied read"))

    get "/sources"

    expect(rows("failed_jobs")).to eq([ [ "Nov 28, 2026, 6:00 p.m.", "SyncJob regulations_gov window", "Sources::Unavailable: regulations_gov window had a failed or unapplied read" ] ])
  end

  it "lists the 50 newest fetches, newest first, each linking to its page" do
    fetches = Array.new(51) { |index| fetch("regulations_gov", "unchanged", now - (51 - index).minutes) }
    newest = fetches.last
    newest.update!(records_seen: 4)

    get "/sources"

    expect(rows("fetches").size).to eq(50)
    expect(rows("fetches").first).to eq([ "Fetch #{newest.id}", "Nov 28, 2026, 5:59 p.m.", "Regulations.gov", "window", "unchanged", "", "4", "0", "0", "0" ])
    expect(html).to have_link("Fetch #{newest.id}", href: "/fetches/#{newest.id}")
    expect(html).to have_no_link("Fetch #{fetches.first.id}", exact: true)
  end

  describe "a fetch's page" do
    it "shows the fetch and the first 4 KB of its body" do
      read = fetch("federal_register", "ok", now - 53.minutes, body: "{" + "a" * 5000, http_status: 200, rate_remaining: 998, records_seen: 3, records_applied: 2, records_unchanged: 1, applied_at: now - 52.minutes)

      get "/fetches/#{read.id}"

      expect(html.find("h1").text).to eq("Fetch #{read.id}")
      expect(html.all("dl div").map { |item| item.text.squish }).to eq([
        "Website Federal Register",
        "Mode window",
        "Request /v4/documents?page%5Bnumber%5D=1",
        "Read Nov 28, 2026, 5:07 p.m. Eastern",
        "Status ok",
        "HTTP status 200",
        "Rate limit remaining 998",
        "Applied Nov 28, 2026, 5:08 p.m. Eastern",
        "Records 3 seen, 2 applied, 1 unchanged, 0 refused"
      ])
      expect(html).to have_text("The first 4 KB of 5,001 bytes, SHA-256 #{Digest::SHA256.hexdigest("{" + "a" * 5000)}")
      expect(html.find("pre").text).to eq("{" + "a" * 4095)
    end

    it "shows a failed fetch's error, and says no body was kept" do
      read = fetch("regulations_gov", "failed", now - 23.minutes, error: "Net::ReadTimeout: Net::ReadTimeout")

      get "/fetches/#{read.id}"

      expect(html).to have_css("dl div", exact_text: "Error Net::ReadTimeout: Net::ReadTimeout")
      expect(html).to have_text("No body was kept.")
      expect(html).to have_no_css("pre")
    end

    it "links a reparsed fetch to the fetch it came from" do
      original = fetch("federal_register", "malformed", now - 2.hours)
      reparsed = fetch("federal_register", "ok", now - 1.hour, replayed_from_id: original.id)

      get "/fetches/#{reparsed.id}"

      expect(html).to have_link("Fetch #{original.id}", href: "/fetches/#{original.id}")
    end

    it "answers 404 for a fetch that does not exist" do
      get "/fetches/0"

      expect(response).to have_http_status(:not_found)
    end
  end
end
