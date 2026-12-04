require "rails_helper"

RSpec.describe Sources::Sync do
  let(:requests) { [] }
  let(:responses) { {} }
  let(:failures) { {} }
  let(:fields) { "&fields[]=document_number&fields[]=title&fields[]=type&fields[]=agencies&fields[]=publication_date&fields[]=comments_close_on&fields[]=dates&fields[]=html_url" }

  let(:http) do
    lambda do |uri, _headers|
      key = CGI.unescape(uri.request_uri)
      requests << key
      raise failures[key] if failures.key?(key)

      responses.fetch(key) { [ 200, {}, uri.host == "api.regulations.gov" ? '{"data":[],"meta":{}}' : '{"results":[]}' ] }
    end
  end

  before { travel_to(Time.utc(2026, 11, 28, 23)) }

  def sync(source)
    Sources.sync(source, "window", transport: Sources::Transport::Live.new(api_key: "testkey", http: http))
  end

  def federal_register_window(slug, page = 1, date: "2026-11-28")
    "/api/v1/documents.json?conditions[agencies][]=#{slug}&conditions[comment_date][gte]=#{date}&per_page=100&page=#{page}#{fields}"
  end

  def regulations_gov_window(agency)
    "/v4/documents?filter[agencyId]=#{agency}&filter[commentEndDate][ge]=2026-11-28&page[size]=250&page[number]=1"
  end

  def results(*numbers)
    [ 200, {}, { results: numbers.map { |number|
      { document_number: number, title: "Notice", type: "Notice", agencies: [ { slug: "centers-for-medicare-medicaid-services" } ], comments_close_on: "2026-12-15", dates: nil }
    } }.to_json ]
  end

  def stored
    Sources::Fetch.order(:id).map { |fetch| [ CGI.unescape(fetch.request_key), fetch.status ] }
  end

  it "reads through the live transport by default, with the key from REGULATIONS_GOV_API_KEY" do
    allow(ENV).to receive(:[]).and_call_original
    allow(ENV).to receive(:[]).with("REGULATIONS_GOV_API_KEY").and_return("keyfromenv")
    allow(Sources::Transport::Live).to receive(:new).and_call_original

    expect { Sources.sync("regulations_gov", "window") }.to raise_error(RuntimeError, "Live requests are disabled in test")
    expect(Sources::Transport::Live).to have_received(:new).with(api_key: "keyfromenv")
  end

  it "refuses a read mode its source does not have" do
    expect { Sources.sync("federal_register", "sweep", transport: Sources::Transport::Live.new(api_key: "testkey", http: http)) }.to raise_error(ArgumentError, /sweep/)
    expect { Sources.sync("regulations_gov", "backfill", transport: Sources::Transport::Live.new(api_key: "testkey", http: http)) }.to raise_error(ArgumentError, /backfill/)
    expect(requests).to eq([])
  end

  it "stores each agency's window as a fetch and applies its claims" do
    responses[federal_register_window("centers-for-medicare-medicaid-services")] = results("2026-21420")

    sync("federal_register")

    expect(stored).to eq([
      [ federal_register_window("centers-for-medicare-medicaid-services"), "ok" ],
      [ federal_register_window("food-and-drug-administration"), "ok" ]
    ])
    expect(Dockets::Claim.pluck(:source_id, :fetch_id)).to eq([ [ "2026-21420", Sources::Fetch.first.id ] ])
    expect(Sources::Fetch.first.applied_at).to eq(Time.utc(2026, 11, 28, 23))
  end

  it "replays a capture the recorder wrote, finding a recording for every request" do
    dir = Pathname(Dir.mktmpdir)
    responses[federal_register_window("centers-for-medicare-medicaid-services")] = results("2026-21420")
    responses[regulations_gov_window("CMS")] = [ 200, {}, { meta: {}, data: [ { id: "CMS-2026-3533-0002", attributes: {
      agencyId: "CMS", docketId: "CMS-2026-3533", frDocNum: "2026-21420", title: "Proposed Rule", documentType: "Proposed Rule",
      commentStartDate: "2026-10-16T04:00:00Z", commentEndDate: "2026-12-16T04:59:59Z", withdrawn: false, lastModifiedDate: "2026-11-20T12:00:00Z"
    } } ] }.to_json ]
    agencies = Rails.application.config_for(:agencies).to_h.transform_keys(&:to_s)
    Sources::Recorder.new(dir: dir, agencies: agencies, transport: Sources::Transport::Live.new(api_key: "testkey", http: http), clock: -> { Time.current }).call

    replay = Sources::Transport::Replay.new(dir)
    Sources.sync("federal_register", "window", transport: replay)
    Sources.sync("regulations_gov", "window", transport: replay)

    expect(Sources::Fetch.pluck(:status)).to eq(%w[ok ok ok ok])
    expect(Dockets::Claim.pluck(:source_id)).to contain_exactly("2026-21420", "CMS-2026-3533-0002")
  ensure
    FileUtils.rm_rf(dir)
  end

  it "asks for today's Eastern date by the demo clock" do
    Dockets::Setting.create!(demo_clock: Time.utc(2026, 11, 28, 3))

    sync("federal_register")

    expect(requests.first).to eq(federal_register_window("centers-for-medicare-medicaid-services", date: "2026-11-27"))
    expect(Sources::Fetch.first.fetched_at).to eq(Time.utc(2026, 11, 28, 3))
  end

  it "reads the next page while a page is full" do
    responses[federal_register_window("centers-for-medicare-medicaid-services")] = results(*Array.new(100) { |index| "2026-2#{format("%04d", index)}" })

    sync("federal_register")

    expect(requests).to eq([
      federal_register_window("centers-for-medicare-medicaid-services"),
      federal_register_window("centers-for-medicare-medicaid-services", 2),
      federal_register_window("food-and-drug-administration")
    ])
  end

  it "keeps paging past a full page that is unchanged since it was applied" do
    responses[federal_register_window("centers-for-medicare-medicaid-services")] = results(*Array.new(100) { |index| "2026-2#{format("%04d", index)}" })
    sync("federal_register")
    requests.clear

    sync("federal_register")

    expect(Sources::Fetch.order(:id).last(3).map(&:status)).to eq(%w[unchanged unchanged unchanged])
    expect(requests).to eq([
      federal_register_window("centers-for-medicare-medicaid-services"),
      federal_register_window("centers-for-medicare-medicaid-services", 2),
      federal_register_window("food-and-drug-administration")
    ])
  end

  it "marks a full page the parser refuses malformed, applies nothing from it and stops that agency's paging" do
    page = JSON.parse(results(*Array.new(100) { |index| "2026-2#{format("%04d", index)}" }).last)
    page["results"].last.delete("title")
    responses[federal_register_window("centers-for-medicare-medicaid-services")] = [ 200, {}, page.to_json ]

    sync("federal_register")

    expect(Sources::Fetch.first).to have_attributes(status: "malformed", applied_at: nil)
    expect(Dockets::Claim.count).to eq(0)
    expect(requests).to eq([ federal_register_window("centers-for-medicare-medicaid-services"), federal_register_window("food-and-drug-administration") ])
  end

  it "marks a body shaped wrong malformed and goes on to the next agency" do
    responses[regulations_gov_window("CMS")] = [ 200, {}, '{"data":null,"meta":{}}' ]

    sync("regulations_gov")

    expect(stored).to eq([ [ regulations_gov_window("CMS"), "malformed" ], [ regulations_gov_window("FDA"), "ok" ] ])
  end

  it "goes on to the next agency when the apply lock times out, then raises Unavailable with the body still unapplied" do
    apply = Dockets.method(:apply)
    allow(Dockets).to receive(:apply).and_invoke(->(*) { raise ActiveRecord::LockWaitTimeout }, apply)

    expect { sync("regulations_gov") }.to raise_error(Sources::Unavailable)
    expect(stored).to eq([ [ regulations_gov_window("CMS"), "ok" ], [ regulations_gov_window("FDA"), "ok" ] ])
    expect(Sources::Fetch.order(:id).pluck(:applied_at)).to eq([ nil, Time.utc(2026, 11, 28, 23) ])
  end

  it "goes on to the next agency when the database refuses a body's records, then raises Unavailable with the body still unapplied" do
    responses[federal_register_window("centers-for-medicare-medicaid-services")] = [ 200, {}, { results: [
      { document_number: "2026-21420", title: "Notice\u0000", type: "Notice", agencies: [ { slug: "centers-for-medicare-medicaid-services" } ], comments_close_on: "2026-12-15", dates: nil }
    ] }.to_json ]

    expect { sync("federal_register") }.to raise_error(Sources::Unavailable)
    expect(stored).to eq([
      [ federal_register_window("centers-for-medicare-medicaid-services"), "ok" ],
      [ federal_register_window("food-and-drug-administration"), "ok" ]
    ])
    expect(Sources::Fetch.order(:id).pluck(:applied_at)).to eq([ nil, Time.utc(2026, 11, 28, 23) ])
  end

  it "logs the database's refusal with the request it came from" do
    allow(Rails.logger).to receive(:error)
    responses[federal_register_window("centers-for-medicare-medicaid-services")] = [ 200, {}, { results: [
      { document_number: "2026-21420", title: "Notice\u0000", type: "Notice", agencies: [ { slug: "centers-for-medicare-medicaid-services" } ], comments_close_on: "2026-12-15", dates: nil }
    ] }.to_json ]

    expect { sync("federal_register") }.to raise_error(Sources::Unavailable)
    expect(Rails.logger).to have_received(:error).with(%r{\Async federal_register window /api/v1/documents\.json\S+: ActiveRecord::\w+: })
  end

  it "stops the run when the provider rate-limits it" do
    responses[regulations_gov_window("CMS")] = [ 429, {}, '{"error":{"code":"OVER_RATE_LIMIT"}}' ]

    sync("regulations_gov")

    expect(stored).to eq([ [ regulations_gov_window("CMS"), "rate_limited" ] ])
  end

  it "does not raise for a retry when a rate limit follows a failed read, so the next hourly run reads again" do
    responses[regulations_gov_window("CMS")] = [ 503, {}, "" ]
    responses[regulations_gov_window("FDA")] = [ 429, {}, '{"error":{"code":"OVER_RATE_LIMIT"}}' ]

    expect { sync("regulations_gov") }.not_to raise_error
    expect(stored).to eq([ [ regulations_gov_window("CMS"), "failed" ], [ regulations_gov_window("FDA"), "rate_limited" ] ])
  end

  [ Net::OpenTimeout, Net::ReadTimeout, SocketError, Errno::ECONNREFUSED, OpenSSL::SSL::SSLError, EOFError, Net::HTTPBadResponse, Net::HTTPHeaderSyntaxError, Zlib::Error ].each do |error|
    it "records a request that raises #{error} as failed, with its error, and goes on to the next agency" do
      failures[regulations_gov_window("CMS")] = error

      expect { sync("regulations_gov") }.to raise_error(Sources::Unavailable)
      expect(stored).to eq([ [ regulations_gov_window("CMS"), "failed" ], [ regulations_gov_window("FDA"), "ok" ] ])
      expect(Sources::Fetch.first).to have_attributes(error: start_with("#{error}: "), http_status: nil)
    end
  end

  it "logs one line for the run with its counts" do
    allow(Rails.logger).to receive(:info)
    responses[federal_register_window("centers-for-medicare-medicaid-services")] = results("2026-21420", "2026-21421")

    sync("federal_register")

    expect(Rails.logger).to have_received(:info).with("sync federal_register window: requests=2 ok=2 unchanged=0 malformed=0 regressed=0 rate_limited=0 failed=0 applied=2 refused=0")
  end

  it "logs the run's line even when the run raises" do
    allow(Rails.logger).to receive(:info)
    responses[regulations_gov_window("CMS")] = [ 503, {}, "Service Unavailable" ]

    expect { sync("regulations_gov") }.to raise_error(Sources::Unavailable)
    expect(Rails.logger).to have_received(:info).with("sync regulations_gov window: requests=2 ok=1 unchanged=0 malformed=0 regressed=0 rate_limited=0 failed=1 applied=0 refused=0")
  end

  it "finishes the other agencies after a failed request, then raises Unavailable" do
    responses[regulations_gov_window("CMS")] = [ 503, {}, "Service Unavailable" ]

    expect { sync("regulations_gov") }.to raise_error(Sources::Unavailable, /regulations_gov/)
    expect(stored).to eq([ [ regulations_gov_window("CMS"), "failed" ], [ regulations_gov_window("FDA"), "ok" ] ])
  end

  describe "sweeps, gone claims and backfill" do
    def run(source, mode, targets: nil)
      Sources.sync(source, mode, transport: Sources::Transport::Live.new(api_key: "testkey", http: http), targets: targets)
    end

    def sweep(docket, page = 1)
      "/v4/documents?filter[docketId]=#{docket}&page[size]=250&page[number]=#{page}"
    end

    def backfill(*numbers)
      "/api/v1/documents/#{numbers.join(",")}.json?#{fields.delete_prefix("&")}"
    end

    def documents(*ids, cites: {})
      [ 200, {}, { meta: {}, data: ids.map { |id| { id: id, attributes: {
        agencyId: "CMS", docketId: id.sub(/-\d{4}\z/, ""), frDocNum: cites[id], title: "Proposed Rule", documentType: "Proposed Rule",
        commentStartDate: "2026-10-16T04:00:00Z", commentEndDate: "2026-12-16T04:59:59Z", withdrawn: false, lastModifiedDate: "2026-11-20T12:00:00Z"
      } } } }.to_json ]
    end

    def claim(id)
      Dockets::Claim.find_by!(source_id: id)
    end

    def window_with(*ids, cites: {})
      responses[regulations_gov_window("CMS")] = documents(*ids, cites: cites)
      run("regulations_gov", "window")
    end

    it "sweeps each open docket that is not a catch-all, and sets aside as gone a claim the complete sweep missed" do
      window_with("CMS-2026-3533-0002", "CMS-2026-3533-0005", "CMS_FRDOC_0001-0001", cites: { "CMS_FRDOC_0001-0001" => "2026-21151" })
      responses[sweep("CMS-2026-3533")] = documents("CMS-2026-3533-0005")
      requests.clear

      expect(run("regulations_gov", "sweep")).to eq([])

      expect(requests).to eq([ sweep("CMS-2026-3533") ])
      expect(Sources::Fetch.last).to have_attributes(mode: "sweep", status: "ok")
      expect(claim("CMS-2026-3533-0002").gone_at).to eq(Time.utc(2026, 11, 28, 23))
      expect(claim("CMS-2026-3533-0005").gone_at).to be_nil
    end

    it "infers nothing from a sweep with a failed page" do
      window_with("CMS-2026-3533-0002", "CMS-2026-3533-0005")
      failures[sweep("CMS-2026-3533")] = Net::ReadTimeout

      run("regulations_gov", "sweep")

      expect(claim("CMS-2026-3533-0002").gone_at).to be_nil
    end

    it "infers nothing from a sweep still full at its last allowed page" do
      stub_const("Sources::Requests::MAX_PAGES", 1)
      window_with("CMS-2026-3533-0002")
      responses[sweep("CMS-2026-3533")] = documents(*Array.new(250) { |index| "CMS-2026-3533-#{format("%04d", index + 10)}" })

      run("regulations_gov", "sweep")

      expect(claim("CMS-2026-3533-0002").gone_at).to be_nil
    end

    it "sweeps only the dockets it is given" do
      run("regulations_gov", "sweep", targets: [ "CMS-2026-3999" ])

      expect(requests).to eq([ sweep("CMS-2026-3999") ])
    end

    it "returns the dockets of open claims a complete window missed" do
      window_with("CMS-2026-3533-0002", "CMS-2026-3533-0005")

      expect(window_with("CMS-2026-3533-0005")).to eq([ "CMS-2026-3533" ])
    end

    it "returns no dockets when the window was incomplete" do
      window_with("CMS-2026-3533-0002", "CMS-2026-3533-0005")
      responses[regulations_gov_window("FDA")] = [ 200, {}, "{" ]

      expect(window_with("CMS-2026-3533-0005")).to eq([])
    end

    it "clears gone for a claim a window sees again, though the window's body is unchanged since it was applied" do
      window_with("CMS-2026-3533-0002", "CMS-2026-3533-0005")
      responses[sweep("CMS-2026-3533")] = documents("CMS-2026-3533-0005")
      run("regulations_gov", "sweep")

      window_with("CMS-2026-3533-0002", "CMS-2026-3533-0005")

      expect(Sources::Fetch.last.status).to eq("unchanged")
      expect(claim("CMS-2026-3533-0002").gone_at).to be_nil
    end

    it "backfills the numbers open dockets cite that no Federal Register claim holds, 20 at a time" do
      ids = Array.new(21) { |index| "CMS-2026-3533-#{format("%04d", index + 10)}" }
      window_with(*ids, cites: ids.each_with_index.to_h { |id, index| [ id, "2026-#{30000 + index}" ] })
      requests.clear

      run("federal_register", "backfill")

      expect(requests).to eq([ backfill(*Array.new(20) { |index| "2026-#{30000 + index}" }), backfill("2026-30020") ])
      expect(Sources::Fetch.last).to have_attributes(source: "federal_register", mode: "backfill", status: "ok")
    end

    it "applies the single document the Federal Register returns unwrapped for one number" do
      window_with("CMS-2026-3533-0002", cites: { "CMS-2026-3533-0002" => "2026-24021" })
      responses[backfill("2026-24021")] = [ 200, {}, { document_number: "2026-24021", title: "Notice", type: "Notice", agencies: [ { slug: "centers-for-medicare-medicaid-services" } ], comments_close_on: "2026-12-15", dates: nil }.to_json ]

      run("federal_register", "backfill")

      expect(Dockets::DocketClaim.where(claim: claim("2026-24021")).pluck(:link_method)).to eq([ "fr_doc_num" ])
    end

    it "retries a failed batch number by number" do
      window_with("CMS-2026-3533-0002", "CMS-2026-3533-0005", cites: { "CMS-2026-3533-0002" => "2026-24021", "CMS-2026-3533-0005" => "2026-24024" })
      responses[backfill("2026-24021", "2026-24024")] = [ 500, {}, "" ]
      requests.clear

      run("federal_register", "backfill")

      expect(requests).to eq([ backfill("2026-24021", "2026-24024"), backfill("2026-24021"), backfill("2026-24024") ])
    end

    it "skips a number for 24 hours after it fails 3 times running, then tries it again" do
      window_with("CMS-2026-3533-0002", cites: { "CMS-2026-3533-0002" => "2026-24021" })
      responses[backfill("2026-24021")] = [ 500, {}, "" ]
      3.times do |hour|
        travel_to(Time.utc(2026, 11, 28, 23) + hour.hours)
        run("federal_register", "backfill")
      end
      requests.clear

      travel_to(Time.utc(2026, 11, 29, 3))
      run("federal_register", "backfill")

      expect(requests).to eq([])
      expect(Sources::Fetch.skipped_numbers(Time.utc(2026, 11, 29, 3))).to eq([ "2026-24021" ])

      travel_to(Time.utc(2026, 11, 30, 2))
      run("federal_register", "backfill")

      expect(requests).to eq([ backfill("2026-24021") ])
    end

    it "backfills only the numbers it is given" do
      run("federal_register", "backfill", targets: [ "2026-24024", "2026-24021" ])

      expect(requests).to eq([ backfill("2026-24021", "2026-24024") ])
    end

    it "closes a docket whose plan has passed at the end of a run, though the run read nothing" do
      window_with("CMS-2026-3533-0002")
      travel_to(Time.utc(2026, 12, 16, 6))
      requests.clear

      run("federal_register", "backfill", targets: [])

      expect(requests).to eq([])
      expect(Dockets::Docket.find_by!(key: "CMS-2026-3533").status).to eq("closed")
    end
  end
end
