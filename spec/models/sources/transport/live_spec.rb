require "rails_helper"

RSpec.describe Sources::Transport::Live do
  let(:requests) { [] }
  let(:http) do
    lambda do |uri, headers|
      requests << { uri: uri.to_s, headers: headers }
      [ 200, { "content-type" => "application/json" }, '{"data":[]}' ]
    end
  end
  let(:transport) { described_class.new(api_key: "test-key", http: http) }

  it "sends the key only in the X-Api-Key header to Regulations.gov" do
    transport.get("regulations_gov", "/v4/documents?filter%5BagencyId%5D=CMS")

    expect(requests).to eq([ { uri: "https://api.regulations.gov/v4/documents?filter%5BagencyId%5D=CMS", headers: { "X-Api-Key" => "test-key" } } ])
  end

  it "sends no key to the Federal Register" do
    transport.get("federal_register", "/api/v1/documents/2026-21420.json")

    expect(requests).to eq([ { uri: "https://www.federalregister.gov/api/v1/documents/2026-21420.json", headers: {} } ])
  end

  it "returns the status, headers and body" do
    expect(transport.get("federal_register", "/api/v1/documents/2026-21420.json"))
      .to eq(Sources::Response.new(status: 200, headers: { "content-type" => "application/json" }, body: '{"data":[]}'))
  end

  it "refuses live requests in test" do
    expect { described_class.new(api_key: "test-key").get("federal_register", "/api/v1/documents/2026-21420.json") }
      .to raise_error("Live requests are disabled in test")
  end
end
