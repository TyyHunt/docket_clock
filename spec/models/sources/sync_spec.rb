require "rails_helper"

RSpec.describe Sources::Sync do
  let(:requests) { [] }
  let(:responses) { {} }
  let(:fields) { "&fields[]=document_number&fields[]=title&fields[]=type&fields[]=agencies&fields[]=publication_date&fields[]=comments_close_on&fields[]=dates&fields[]=html_url" }

  let(:http) do
    lambda do |uri, _headers|
      key = CGI.unescape(uri.request_uri)
      requests << key
      responses.fetch(key) { [ 200, {}, uri.host == "api.regulations.gov" ? '{"data":[],"meta":{}}' : '{"results":[]}' ] }
    end
  end

  before { travel_to(Time.utc(2026, 11, 28, 23)) }

  def sync(source)
    Sources.sync(source, transport: Sources::Transport::Live.new(api_key: "test-key", http: http))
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

  it "asks for today's Eastern date by the demo clock" do
    Dockets::Setting.create!(demo_clock: Time.utc(2026, 11, 27, 20, 37))

    sync("federal_register")

    expect(requests.first).to eq(federal_register_window("centers-for-medicare-medicaid-services", date: "2026-11-27"))
    expect(Sources::Fetch.first.fetched_at).to eq(Time.utc(2026, 11, 27, 20, 37))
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

  it "marks a body the parser refuses malformed, applies nothing and stops that agency's paging" do
    responses[federal_register_window("centers-for-medicare-medicaid-services")] = [ 200, {}, '{"results": [' ]

    sync("federal_register")

    expect(Sources::Fetch.first).to have_attributes(status: "malformed", applied_at: nil)
    expect(requests.size).to eq(2)
  end

  it "stops the run when the provider rate-limits it" do
    responses[regulations_gov_window("CMS")] = [ 429, {}, '{"error":{"code":"OVER_RATE_LIMIT"}}' ]

    sync("regulations_gov")

    expect(stored).to eq([ [ regulations_gov_window("CMS"), "rate_limited" ] ])
  end

  it "finishes the other agencies after a failed request, then raises Unavailable" do
    responses[regulations_gov_window("CMS")] = [ 503, {}, "Service Unavailable" ]

    expect { sync("regulations_gov") }.to raise_error(Sources::Unavailable, /regulations_gov/)
    expect(stored).to eq([ [ regulations_gov_window("CMS"), "failed" ], [ regulations_gov_window("FDA"), "ok" ] ])
  end
end
