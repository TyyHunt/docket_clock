require "rails_helper"

RSpec.describe Sources::Recorder do
  let(:dir) { Pathname(Dir.mktmpdir) }
  let(:requests) { [] }
  let(:responses) { {} }

  let(:http) do
    lambda do |uri, _headers|
      key = CGI.unescape(uri.request_uri)
      requests << key
      responses.fetch(key) { [ 200, {}, uri.host == "api.regulations.gov" ? '{"data":[]}' : '{"results":[]}' ] }
    end
  end

  after { FileUtils.rm_rf(dir) }

  def record(now: Time.utc(2026, 11, 28, 23))
    transport = Sources::Transport::Live.new(api_key: "test-key", http: http)
    described_class.new(dir: dir, agencies: { "CMS" => "centers-for-medicare-medicaid-services" }, transport: transport, clock: -> { now }).call
  end

  def rg_page(*documents)
    [ 200, {}, { data: documents.map { |attributes| { attributes: attributes } } }.to_json ]
  end

  it "asks for documents closing on or after today's Eastern date" do
    record(now: Time.utc(2026, 11, 29, 3))

    expect(requests).to eq([
      "/api/v1/documents.json?conditions[agencies][]=centers-for-medicare-medicaid-services&conditions[comment_date][gte]=2026-11-28&per_page=100&page=1",
      "/v4/documents?filter[agencyId]=CMS&filter[commentEndDate][ge]=2026-11-28&page[size]=250&page[number]=1"
    ])
  end

  it "writes each body with a sidecar naming its request" do
    responses["/api/v1/documents.json?conditions[agencies][]=centers-for-medicare-medicaid-services&conditions[comment_date][gte]=2026-11-28&per_page=100&page=1"] =
      [ 200, { "content-type" => "application/json" }, '{"results":[]}' ]

    record

    expect(dir.join("federal_register/window-CMS-1.json").read).to eq('{"results":[]}')
    sidecar = JSON.parse(dir.join("federal_register/window-CMS-1.meta.json").read)
    expect(sidecar).to eq(
      "source" => "federal_register",
      "mode" => "window",
      "request_key" => "/api/v1/documents.json?conditions%5Bagencies%5D%5B%5D=centers-for-medicare-medicaid-services&conditions%5Bcomment_date%5D%5Bgte%5D=2026-11-28&per_page=100&page=1",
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
    responses["/api/v1/documents.json?conditions[agencies][]=centers-for-medicare-medicaid-services&conditions[comment_date][gte]=2026-11-28&per_page=100&page=1"] =
      [ 200, {}, { results: [ { document_number: numbers.first } ] }.to_json ]
    responses["/v4/documents?filter[agencyId]=CMS&filter[commentEndDate][ge]=2026-11-28&page[size]=250&page[number]=1"] =
      rg_page(*numbers.map { |number| { docketId: "CMS_FRDOC_0001", frDocNum: number } }, { docketId: "CMS_FRDOC_0001", frDocNum: nil })

    record

    expect(requests.grep(%r{\A/api/v1/documents/})).to eq([
      "/api/v1/documents/#{numbers[1..20].join(",")}.json",
      "/api/v1/documents/#{numbers[21]}.json"
    ])
    expect(dir.join("federal_register/backfill-2.meta.json")).to exist
  end

  it "keeps a failed response and stops paging" do
    responses["/v4/documents?filter[agencyId]=CMS&filter[commentEndDate][ge]=2026-11-28&page[size]=250&page[number]=1"] =
      [ 503, {}, "Service Unavailable" ]

    record

    expect(dir.join("regulations_gov/window-CMS-1.json").read).to eq("Service Unavailable")
    expect(requests.grep(/page\[number\]=2/)).to be_empty
  end
end
