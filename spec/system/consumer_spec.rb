require "rails_helper"
require_relative "../../contrib/consumer/consumer"

RSpec.describe "The feed consumer", type: :system do
  fixtures :users

  it "reads the app's feed over HTTP into its state file, and resumes from its cursor" do
    travel_to(Time.utc(2026, 11, 28, 23))
    read(regulations_gov("CMS-2026-3533-0002", "CMS-2026-3533", Time.utc(2026, 12, 16, 4, 59, 59)))
    _token, secret = ApiToken.issue(user: users(:demo), name: "Consumer")
    visit "/"
    server = Capybara.current_session.server
    state_path = File.join(Dir.mktmpdir, "state.json")
    out = StringIO.new

    Consumer.new(base_url: "http://#{server.host}:#{server.port}", token: secret, state_path: state_path, out: out).run(once: true)

    event = Dockets::Event.sole
    expect(out.string).to eq("#{event.id} docket.opened CMS-2026-3533 single_source 2026-12-16T04:59:59Z\n")
    expect(JSON.parse(File.read(state_path))).to include("cursor" => event.id)
    expect(ApiToken.sole.last_event_id).to eq(event.id)
  ensure
    FileUtils.rm_rf(File.dirname(state_path)) if state_path
  end
end
