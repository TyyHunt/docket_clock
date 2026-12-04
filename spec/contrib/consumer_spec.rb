require "spec_helper"
require "tmpdir"
require "stringio"
require_relative "../../contrib/consumer/consumer"

RSpec.describe Consumer do
  let(:dir) { Dir.mktmpdir }
  let(:state_path) { File.join(dir, "state.json") }
  let(:out) { StringIO.new }
  let(:sleeps) { [] }
  let(:requests) { [] }
  let(:feed) { [ event(1, "CMS-2026-3533", "2026-12-16T04:59:59Z"), event(2, "CMS-2026-3700", "2026-12-20T04:59:59Z"), event(4, "CMS-2026-3533", "2026-12-23T04:59:59Z", kind: "docket.deadline_changed") ] }

  let(:feed_http) do
    lambda do |uri, token|
      requests << [ uri.to_s, token ]
      after = URI.decode_www_form(uri.query).to_h.fetch("after").to_i
      page = feed.select { |item| item["id"] > after }.first(2)
      [ 200, {}, JSON.generate("events" => page, "next_after" => page.last ? page.last["id"] : after, "head" => feed.last["id"]) ]
    end
  end

  after { FileUtils.rm_rf(dir) }

  def event(id, key, plan, kind: "docket.opened")
    {
      "id" => id, "kind" => kind, "occurred_at" => "2026-11-28T23:00:00Z",
      "docket" => { "key" => key, "agency" => "CMS", "title" => "Notice", "status" => "single_source", "rule" => "D4", "plan_closes_at" => plan, "plan_precision" => "instant" },
      "previous" => { "status" => nil, "plan_closes_at" => nil }
    }
  end

  def consumer(http: feed_http, rename: File.method(:rename))
    described_class.new(base_url: "http://localhost:3000", token: "secret", state_path: state_path, http: http, sleep: ->(seconds) { sleeps << seconds }, out: out, rename: rename, limit: 2)
  end

  def state
    JSON.parse(File.read(state_path))
  end

  it "applies each event to its local copy, saves the copy and cursor together, and stops once caught up" do
    consumer.run(once: true)

    expect(requests).to eq([
      [ "http://localhost:3000/api/v1/events?after=0&limit=2", "secret" ],
      [ "http://localhost:3000/api/v1/events?after=2&limit=2", "secret" ],
      [ "http://localhost:3000/api/v1/events?after=4&limit=2", "secret" ]
    ])
    expect(state).to eq(
      "cursor" => 4,
      "dockets" => {
        "CMS-2026-3533" => feed[2]["docket"].merge("event_id" => 4),
        "CMS-2026-3700" => feed[1]["docket"].merge("event_id" => 2)
      }
    )
    expect(out.string).to eq(
      "1 docket.opened CMS-2026-3533 single_source 2026-12-16T04:59:59Z\n" \
      "2 docket.opened CMS-2026-3700 single_source 2026-12-20T04:59:59Z\n" \
      "4 docket.deadline_changed CMS-2026-3533 single_source 2026-12-23T04:59:59Z\n"
    )
  end

  it "resumes after a restart from the cursor it saved" do
    consumer.run(once: true)
    feed << event(7, "CMS-2026-3700", "2026-12-27T04:59:59Z", kind: "docket.deadline_changed")
    requests.clear

    consumer.run(once: true)

    expect(requests.first.first).to eq("http://localhost:3000/api/v1/events?after=4&limit=2")
    expect(state).to include("cursor" => 7)
  end

  it "replays from cursor 0 and writes back the same bytes" do
    consumer.run(once: true)
    saved = File.binread(state_path)
    File.write(state_path, JSON.generate(state.merge("cursor" => 0)))
    out.string = +""

    consumer.run(once: true)

    expect(File.binread(state_path)).to eq(saved)
    expect(out.string).to eq("")
  end

  it "writes its state only when a page brings events" do
    renames = 0
    counting = lambda do |from, to|
      renames += 1
      File.rename(from, to)
    end

    consumer(rename: counting).run(once: true)
    consumer(rename: counting).run(once: true)

    expect(renames).to eq(2)
  end

  it "keeps its old state when killed before the rename, and reaches the same state after a restart" do
    renames = 0
    dying = lambda do |from, to|
      renames += 1
      raise Interrupt if renames == 2

      File.rename(from, to)
    end

    expect { consumer(rename: dying).run(once: true) }.to raise_error(Interrupt)
    expect(state).to include("cursor" => 2)

    consumer.run(once: true)

    expect(state).to include("cursor" => 4)
    expect(state["dockets"]["CMS-2026-3533"]).to include("event_id" => 4)
  end

  it "waits as long as Retry-After says when rate limited, then asks again" do
    calls = 0
    http = lambda do |uri, token|
      calls += 1
      next [ 429, { "retry-after" => "7" }, "{}" ] if calls == 1

      feed_http.call(uri, token)
    end

    consumer(http: http).run(once: true)

    expect(sleeps).to eq([ 7 ])
    expect(state).to include("cursor" => 4)
  end

  it "backs off after failures, doubling up to 60 seconds" do
    calls = 0
    http = lambda do |uri, token|
      calls += 1
      raise Errno::ECONNREFUSED if calls <= 7 && calls.odd?
      next [ 503, {}, "Service Unavailable" ] if calls <= 7

      feed_http.call(uri, token)
    end

    consumer(http: http).run(once: true)

    expect(sleeps).to eq([ 1, 2, 4, 8, 16, 32, 60 ])
    expect(state).to include("cursor" => 4)
  end

  it "backs off after a TLS error or a malformed status line" do
    calls = 0
    http = lambda do |uri, token|
      calls += 1
      raise OpenSSL::SSL::SSLError if calls == 1
      raise Net::HTTPBadResponse if calls == 2

      feed_http.call(uri, token)
    end

    consumer(http: http).run(once: true)

    expect(sleeps).to eq([ 1, 2 ])
    expect(state).to include("cursor" => 4)
  end

  it "stops when the server redirects, since the URL is not the app's" do
    calls = 0
    http = lambda do |uri, token|
      calls += 1
      next [ 302, { "location" => "https://localhost:3000/" }, "" ] if calls == 1

      feed_http.call(uri, token)
    end

    expect { consumer(http: http).run(once: true) }
      .to raise_error(RuntimeError, "The server answered 302; check DOCKET_CLOCK_TOKEN and DOCKET_CLOCK_URL.")
  end

  it "stops when the server refuses its token" do
    expect { consumer(http: ->(_uri, _token) { [ 401, {}, "{}" ] }).run(once: true) }
      .to raise_error(RuntimeError, "The server answered 401; check DOCKET_CLOCK_TOKEN and DOCKET_CLOCK_URL.")
  end
end
