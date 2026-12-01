require "rails_helper"

RSpec.describe "Golden dockets" do
  let(:path) { Rails.root.join("spec/golden/dockets.yml") }

  it "replays every capture into the first 10 dockets on the board in spec/golden/dockets.yml" do
    skip "No captures yet: run bin/record" if Demo.new.capture_times.empty?

    Demo.new(out: StringIO.new).replay
    found = Dockets.board.dockets.first(10).to_h do |docket|
      [ docket.key, {
        "status" => docket.status,
        "rule" => docket.rule,
        "plan_closes_at" => docket.plan_closes_at&.utc&.iso8601,
        "plan_precision" => docket.plan_precision,
        "claims" => docket.docket_claims.map { |link| [ link.claim.source_id, link.link_method, link.set_aside_reason ] }.sort
      } ]
    end
    path.write(found.to_yaml) if ENV["UPDATE_GOLDEN"] == "1"

    expect(found).to eq(YAML.load_file(path))
  end
end
