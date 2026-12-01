require "rails_helper"

RSpec.describe Demo do
  include Claims

  let(:root) { Pathname(Dir.mktmpdir) }
  let(:out) { StringIO.new }
  let(:responses) { {} }

  after { FileUtils.rm_rf(root) }

  def capture(name, documents)
    http = lambda do |uri, _headers|
      key = CGI.unescape(uri.request_uri)
      responses.fetch(key) { [ 200, {}, uri.host == "api.regulations.gov" ? { data: documents, meta: {} }.to_json : '{"results":[]}' ] }
    end
    at = Time.strptime(name, "%Y-%m-%dT%H%M%S%z")
    transport = Sources::Transport::Live.new(api_key: "testkey", http: http)
    Sources::Recorder.new(dir: root.join(name), agencies: Rails.application.config_for(:agencies).to_h.transform_keys(&:to_s), transport: transport, clock: -> { at }).call
  end

  def document(closes_at, modified_at)
    { id: "CMS-2026-3533-0002", attributes: {
      agencyId: "CMS", docketId: "CMS-2026-3533", frDocNum: "2026-21420", title: "Medicare Program; Proposed Rule", documentType: "Proposed Rule",
      commentStartDate: "2026-10-16T04:00:00Z", commentEndDate: closes_at, withdrawn: false, lastModifiedDate: modified_at
    } }
  end

  it "replays each capture in time order with the demo clock at its time, and leaves the clock at the last" do
    capture("2026-11-28T203700Z", [ document("2026-12-23T04:59:59Z", "2026-11-28T12:00:00Z") ])
    capture("2026-11-27T203700Z", [ document("2026-12-16T04:59:59Z", "2026-11-20T12:00:00Z") ])
    root.join("README").write("not a capture")

    described_class.new(root: root, out: out).replay

    expect(Sources::Fetch.order(:id).pluck(:fetched_at).uniq).to eq([ Time.utc(2026, 11, 27, 20, 37), Time.utc(2026, 11, 28, 20, 37) ])
    expect(Dockets::Event.order(:id).pluck(:kind)).to eq(%w[docket.opened docket.deadline_changed])
    expect(Dockets::Docket.find_by!(key: "CMS-2026-3533").plan_closes_at).to eq(Time.utc(2026, 12, 23, 4, 59, 59))
    expect(Dockets::Clock.now).to eq(Time.utc(2026, 11, 28, 20, 37))
    expect(out.string).to eq("Replayed 2026-11-27T203700Z\nReplayed 2026-11-28T203700Z\n")
  end

  it "replays the sweeps and backfill a capture holds, finding a recording for every request" do
    capture("2026-11-27T203700Z", [ document("2026-12-16T04:59:59Z", "2026-11-20T12:00:00Z") ])

    described_class.new(root: root, out: out).replay

    expect(out.string).to eq("Replayed 2026-11-27T203700Z\n")
    expect(Sources::Fetch.order(:id).pluck(:source, :mode)).to eq([
      %w[federal_register window], %w[federal_register window], %w[regulations_gov window], %w[regulations_gov window],
      %w[regulations_gov sweep], %w[federal_register backfill]
    ])
  end

  it "reports a window the capture holds as failed, and goes on" do
    responses["/v4/documents?filter[agencyId]=CMS&filter[commentEndDate][ge]=2026-11-27&page[size]=250&page[number]=1"] = [ 503, {}, "Service Unavailable" ]
    capture("2026-11-27T203700Z", [])
    capture("2026-11-28T203700Z", [ document("2026-12-23T04:59:59Z", "2026-11-28T12:00:00Z") ])

    described_class.new(root: root, out: out).replay

    expect(out.string).to eq(
      "2026-11-27T203700Z: regulations_gov window had a failed or unapplied read\n" \
      "Replayed 2026-11-27T203700Z\n" \
      "Replayed 2026-11-28T203700Z\n"
    )
    expect(Dockets::Docket.count).to eq(1)
  end

  it "reports a capture that lacks a request, and goes on" do
    root.join("2026-11-27T203700Z").mkpath
    capture("2026-11-28T203700Z", [ document("2026-12-23T04:59:59Z", "2026-11-28T12:00:00Z") ])

    described_class.new(root: root, out: out).replay

    expect(out.string).to match(
      %r{\A2026-11-27T203700Z: No recording for federal_register /.+\n2026-11-27T203700Z: No recording for regulations_gov /.+\nReplayed 2026-11-27T203700Z\nReplayed 2026-11-28T203700Z\n\z}
    )
    expect(Dockets::Docket.count).to eq(1)
  end

  it "empties every table the app fills, people and tokens included, restarts the ids and deletes the consumer's state" do
    travel_to(Time.utc(2026, 11, 28, 23))
    read(regulations_gov("CMS-2026-3533-0002", "CMS-2026-3533", Time.utc(2026, 12, 16, 4, 59, 59)))
    user = User.create!(email_address: "someone@example.com", password: "a long passphrase")
    ApiToken.issue(user: user, name: "bin/demo")
    Session.create!(user: user)
    Dockets::Setting.upsert({ id: 1, demo_clock: Time.current })
    state = root.join("state.json").tap { |path| path.write("{}") }

    described_class.new(root: root, out: out).reset(state)

    expect([ Sources::Fetch, Dockets::Claim, Dockets::Docket, Dockets::DocketClaim, Dockets::Event, Dockets::Setting, ApiToken, Session, User ].map(&:count)).to all(eq(0))
    expect(state).not_to exist
    read(regulations_gov("CMS-2026-3533-0002", "CMS-2026-3533", Time.utc(2026, 12, 16, 4, 59, 59)))
    expect(Dockets::Event.sole.id).to eq(1)
  end

  it "says when there is no capture to replay" do
    described_class.new(root: root.join("missing"), out: out).replay

    expect(out.string).to eq("No captures in #{root.join("missing")}; run bin/record first.\n")
  end

  {
    [ "development", "docket_clock_development" ] => true,
    [ "test", "docket_clock_test" ] => false,
    [ "production", "docket_clock_production" ] => false,
    [ "production", "docket_clock_development" ] => false,
    [ "development", "docket_clock_production" ] => false,
    [ "development", "docket_clock_development_copy" ] => false
  }.each do |(env, database), allowed|
    it "#{allowed ? "allows" : "refuses"} a reset of #{database} in #{env}" do
      expect(described_class.allowed?(env, database)).to be(allowed)
    end
  end
end
