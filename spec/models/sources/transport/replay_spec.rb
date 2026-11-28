require "rails_helper"

RSpec.describe Sources::Transport::Replay do
  let(:dir) { Pathname(Dir.mktmpdir) }

  after { FileUtils.rm_rf(dir) }

  def write_recording(source:, request_key:, body:, status: 200, headers: {}, name: "window-CMS-1")
    dir.join(source).mkpath
    dir.join(source, "#{name}.json").write(body)
    dir.join(source, "#{name}.meta.json").write({ source: source, mode: "window", request_key: request_key, http_status: status, headers: headers, fetched_at: "2026-11-28T23:00:00Z" }.to_json)
  end

  it "returns the recorded response for a request key" do
    write_recording(source: "regulations_gov", request_key: "/v4/documents?filter%5BagencyId%5D=CMS", body: '{"data":[]}', headers: { "x-ratelimit-remaining" => "999" })

    expect(described_class.new(dir).get("regulations_gov", "/v4/documents?filter%5BagencyId%5D=CMS"))
      .to eq(Sources::Response.new(status: 200, headers: { "x-ratelimit-remaining" => "999" }, body: '{"data":[]}'))
  end

  it "raises on a request with no recording, naming it" do
    write_recording(source: "regulations_gov", request_key: "/v4/documents?filter%5BagencyId%5D=CMS", body: '{"data":[]}')

    expect { described_class.new(dir).get("regulations_gov", "/v4/documents?filter%5BagencyId%5D=FDA") }
      .to raise_error(described_class::UnknownRequest, "No recording for regulations_gov /v4/documents?filter%5BagencyId%5D=FDA")
  end

  it "does not answer one source's request from another's recording" do
    write_recording(source: "regulations_gov", request_key: "/v4/documents?filter%5BagencyId%5D=CMS", body: '{"data":[]}')

    expect { described_class.new(dir).get("federal_register", "/v4/documents?filter%5BagencyId%5D=CMS") }
      .to raise_error(described_class::UnknownRequest)
  end

  it "refuses two recordings of the same request, naming both" do
    write_recording(source: "regulations_gov", request_key: "/v4/documents?filter%5BagencyId%5D=CMS", body: '{"data":[]}')
    write_recording(source: "regulations_gov", request_key: "/v4/documents?filter%5BagencyId%5D=CMS", body: "{", name: "window-CMS-1_injected")

    expect { described_class.new(dir) }
      .to raise_error(described_class::DuplicateRecording, %r{window-CMS-1_injected.meta.json repeats .*window-CMS-1.meta.json})
  end

  it "replays what the recorder wrote" do
    http = ->(uri, _headers) { [ 200, {}, uri.host == "api.regulations.gov" ? '{"data":[]}' : '{"results":[]}' ] }
    transport = Sources::Transport::Live.new(api_key: "test-key", http: http)
    Sources::Recorder.new(dir: dir, agencies: { "CMS" => "centers-for-medicare-medicaid-services" }, transport: transport, clock: -> { Time.utc(2026, 11, 28, 23) }).call
    request_key = "/v4/documents?#{URI.encode_www_form("filter[agencyId]" => "CMS", "filter[commentEndDate][ge]" => "2026-11-28", "page[size]" => 250, "page[number]" => 1)}"

    expect(described_class.new(dir).get("regulations_gov", request_key).body).to eq('{"data":[]}')
  end
end
