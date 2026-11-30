require "rails_helper"

RSpec.describe Sources::Recorder do
  let(:dir) { Pathname(Dir.mktmpdir) }
  let(:requests) { [] }
  let(:responses) { {} }
  let(:failures) { {} }
  let(:fields) { "&fields[]=document_number&fields[]=title&fields[]=type&fields[]=agencies&fields[]=publication_date&fields[]=comments_close_on&fields[]=dates&fields[]=html_url" }
  let(:federal_register_window) { "/api/v1/documents.json?conditions[agencies][]=centers-for-medicare-medicaid-services&conditions[comment_date][gte]=2026-11-28&per_page=100&page=1#{fields}" }

  let(:http) do
    lambda do |uri, _headers|
      key = CGI.unescape(uri.request_uri)
      requests << key
      raise failures[key] if failures.key?(key)

      responses.fetch(key) { [ 200, {}, uri.host == "api.regulations.gov" ? '{"data":[]}' : '{"results":[]}' ] }
    end
  end

  after { FileUtils.rm_rf(dir) }

  def record(now: Time.utc(2026, 11, 28, 23))
    transport = Sources::Transport::Live.new(api_key: "testkey", http: http)
    described_class.new(dir: dir, agencies: { "CMS" => "centers-for-medicare-medicaid-services" }, transport: transport, clock: -> { now }).call
  end

  def rg_page(*documents)
    [ 200, {}, { data: documents.map { |attributes| { attributes: attributes } } }.to_json ]
  end

  it "asks for documents closing on or after today's Eastern date" do
    record(now: Time.utc(2026, 11, 29, 3))

    expect(requests).to eq([
      federal_register_window,
      "/v4/documents?filter[agencyId]=CMS&filter[commentEndDate][ge]=2026-11-28&page[size]=250&page[number]=1"
    ])
  end

  it "writes each body with a sidecar naming its request" do
    responses[federal_register_window] =
      [ 200, { "content-type" => "application/json" }, '{"results":[]}' ]

    record

    expect(dir.join("federal_register/window-CMS-1.json").read).to eq('{"results":[]}')
    sidecar = JSON.parse(dir.join("federal_register/window-CMS-1.meta.json").read)
    expect(CGI.unescape(sidecar.delete("request_key"))).to eq(federal_register_window)
    expect(sidecar).to eq(
      "source" => "federal_register",
      "mode" => "window",
      "http_status" => 200,
      "headers" => { "content-type" => "application/json" },
      "fetched_at" => "2026-11-28T23:00:00Z"
    )
  end

  it "reads the next page while a page is full" do
    responses["/v4/documents?filter[agencyId]=CMS&filter[commentEndDate][ge]=2026-11-28&page[size]=250&page[number]=1"] =
      rg_page(*Array.new(250) { { docketId: "CMS_FRDOC_0001" } })

    record

    expect(requests).to include("/v4/documents?filter[agencyId]=CMS&filter[commentEndDate][ge]=2026-11-28&page[size]=250&page[number]=2")
    expect(requests).not_to include("/v4/documents?filter[agencyId]=CMS&filter[commentEndDate][ge]=2026-11-28&page[size]=250&page[number]=3")
  end

  it "sweeps each Regulations.gov docket except catch-all dockets" do
    responses["/v4/documents?filter[agencyId]=CMS&filter[commentEndDate][ge]=2026-11-28&page[size]=250&page[number]=1"] =
      rg_page({ docketId: "CMS-2026-3533" }, { docketId: "CMS_FRDOC_0001" }, { docketId: "CMS-2026-3533" })

    record

    expect(requests.grep(/docketId/)).to eq([ "/v4/documents?filter[docketId]=CMS-2026-3533&page[size]=250&page[number]=1" ])
    expect(dir.join("regulations_gov/sweep-CMS-2026-3533-1.json")).to exist
  end

  it "looks up Federal Register numbers the windows missed, 20 at a time" do
    numbers = Array.new(22) { |i| format("2026-%05d", 30000 + i) }
    responses[federal_register_window] =
      [ 200, {}, { results: [ { document_number: numbers.first } ] }.to_json ]
    responses["/v4/documents?filter[agencyId]=CMS&filter[commentEndDate][ge]=2026-11-28&page[size]=250&page[number]=1"] =
      rg_page(*numbers.map { |number| { docketId: "CMS_FRDOC_0001", frDocNum: number } }, { docketId: "CMS_FRDOC_0001", frDocNum: nil })

    record

    expect(requests.grep(%r{\A/api/v1/documents/})).to eq([
      "/api/v1/documents/#{numbers[1..20].join(",")}.json?#{fields.delete_prefix("&")}",
      "/api/v1/documents/#{numbers[21]}.json?#{fields.delete_prefix("&")}"
    ])
    expect(dir.join("federal_register/backfill-2.meta.json")).to exist
  end

  it "looks up only numbers made of letters, digits and hyphens" do
    responses["/v4/documents?filter[agencyId]=CMS&filter[commentEndDate][ge]=2026-11-28&page[size]=250&page[number]=1"] =
      rg_page(*[ "2026-30001", "2026-30002 ", "2026/30003", "2026-30004,2026-30005" ].map { |number| { docketId: "CMS_FRDOC_0001", frDocNum: number } })

    record

    expect(requests.grep(%r{\A/api/v1/documents/})).to eq([ "/api/v1/documents/2026-30001.json?#{fields.delete_prefix("&")}" ])
  end

  it "looks up the missed numbers in sorted order, so a sync can ask for the same batches" do
    responses["/v4/documents?filter[agencyId]=CMS&filter[commentEndDate][ge]=2026-11-28&page[size]=250&page[number]=1"] =
      rg_page({ docketId: "CMS_FRDOC_0001", frDocNum: "2026-30002" }, { docketId: "CMS_FRDOC_0001", frDocNum: "2026-30001" })

    record

    expect(requests.grep(%r{\A/api/v1/documents/})).to eq([ "/api/v1/documents/2026-30001,2026-30002.json?#{fields.delete_prefix("&")}" ])
  end

  it "sweeps only docket ids made of letters, digits, hyphens and underscores" do
    responses["/v4/documents?filter[agencyId]=CMS&filter[commentEndDate][ge]=2026-11-28&page[size]=250&page[number]=1"] =
      rg_page({ docketId: "CMS-2026-3533" }, { docketId: "../CMS-2026-3534" }, { docketId: "CMS 2026 3535" })

    record

    expect(requests.grep(/docketId/)).to eq([ "/v4/documents?filter[docketId]=CMS-2026-3533&page[size]=250&page[number]=1" ])
  end

  it "keeps a 200 that is not JSON and stops reading that list" do
    responses["/v4/documents?filter[agencyId]=CMS&filter[commentEndDate][ge]=2026-11-28&page[size]=250&page[number]=1"] =
      [ 200, {}, "<html>Down for maintenance</html>" ]

    record

    expect(dir.join("regulations_gov/window-CMS-1.json").read).to eq("<html>Down for maintenance</html>")
    expect(requests.grep(/page\[number\]=2/)).to be_empty
  end

  it "keeps a 200 whose JSON has another shape, and stops reading that list" do
    responses[federal_register_window] = [ 200, {}, '{"results":null}' ]
    responses["/v4/documents?filter[agencyId]=CMS&filter[commentEndDate][ge]=2026-11-28&page[size]=250&page[number]=1"] = [ 200, {}, '{"data":["x",1]}' ]

    record

    expect(dir.join("federal_register/window-CMS-1.json").read).to eq('{"results":null}')
    expect(dir.join("regulations_gov/window-CMS-1.json").read).to eq('{"data":["x",1]}')
  end

  it "keeps nothing and raises when the terminal closes" do
    failures[federal_register_window] = SignalException.new("HUP")

    expect { record }.to raise_error(SignalException)
    expect(dir).not_to exist
  end

  [ RuntimeError, Interrupt ].each do |error|
    it "keeps nothing and raises when a request raises #{error}" do
      failures["/v4/documents?filter[agencyId]=CMS&filter[commentEndDate][ge]=2026-11-28&page[size]=250&page[number]=1"] = error

      expect { record }.to raise_error(error)
      expect(dir).not_to exist
    end
  end

  it "keeps a failed response and stops paging" do
    responses["/v4/documents?filter[agencyId]=CMS&filter[commentEndDate][ge]=2026-11-28&page[size]=250&page[number]=1"] =
      [ 503, {}, "Service Unavailable" ]

    record

    expect(dir.join("regulations_gov/window-CMS-1.json").read).to eq("Service Unavailable")
    expect(requests.grep(/page\[number\]=2/)).to be_empty
  end
end
