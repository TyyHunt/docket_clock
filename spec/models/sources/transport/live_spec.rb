require "rails_helper"

RSpec.describe Sources::Transport::Live do
  let(:requests) { [] }
  let(:http) do
    lambda do |uri, headers|
      requests << { uri: uri.to_s, headers: headers }
      [ 200, { "content-type" => "application/json" }, '{"data":[]}' ]
    end
  end
  let(:transport) { described_class.new(api_key: "testkey", http: http) }

  it "sends the key only in the X-Api-Key header to Regulations.gov" do
    transport.get("regulations_gov", "/v4/documents?filter%5BagencyId%5D=CMS")

    expect(requests).to eq([ { uri: "https://api.regulations.gov/v4/documents?filter%5BagencyId%5D=CMS", headers: { "X-Api-Key" => "testkey" } } ])
  end

  it "sends no key to the Federal Register, and needs none" do
    described_class.new(api_key: nil, http: http).get("federal_register", "/api/v1/documents/2026-21420.json")

    expect(requests).to eq([ { uri: "https://www.federalregister.gov/api/v1/documents/2026-21420.json", headers: {} } ])
  end

  it "returns the status, headers and body" do
    expect(transport.get("federal_register", "/api/v1/documents/2026-21420.json"))
      .to eq(Sources::Response.new(status: 200, headers: { "content-type" => "application/json" }, body: '{"data":[]}'))
  end

  [ nil, "", "abc\r\nX-Other: 1", "abc def" ].each do |key|
    it "refuses to send #{key.inspect} as a key, without naming it" do
      expect { described_class.new(api_key: key, http: http).get("regulations_gov", "/v4/documents") }
        .to raise_error(ArgumentError, "REGULATIONS_GOV_API_KEY is missing or is not an api.data.gov key")
      expect(requests).to be_empty
    end
  end

  it "waits 10 seconds to connect and 10 to read, and never resends a request" do
    allow(Rails).to receive(:env).and_return(ActiveSupport::EnvironmentInquirer.new("production"))
    allow(Net::HTTP).to receive(:start).and_return(instance_double(Net::HTTPOK, code: "200", each_header: {}, body: "{}"))

    described_class.net_http(URI("https://www.federalregister.gov/api/v1/documents.json"), {})

    expect(Net::HTTP).to have_received(:start).with("www.federalregister.gov", 443, use_ssl: true, open_timeout: 10, read_timeout: 10, max_retries: 0)
  end

  it "refuses live requests in test" do
    expect { described_class.new(api_key: "testkey").get("federal_register", "/api/v1/documents/2026-21420.json") }
      .to raise_error("Live requests are disabled in test")
  end
end
