require "rails_helper"

RSpec.describe "Golden dockets" do
  let(:path) { Rails.root.join("spec/golden/dockets.yml") }

  it "replays every capture into spec/golden/dockets.yml and the two plans worked out by hand", :aggregate_failures do
    out = StringIO.new
    Demo.new(out: out).replay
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
    plans = Dockets::Docket.where(key: [ "CMS-2026-3533", "FDA-2026-D-11783" ]).to_h do |docket|
      [ docket.key, [ docket.status, docket.rule, docket.plan_closes_at.utc.iso8601 ] ]
    end

    expect(out.string.lines).to all(start_with("Replayed "))
    expect(found).to eq(YAML.load_file(path))
    expect(plans).to eq(
      "CMS-2026-3533" => [ "conflict", "D7", "2026-12-15T22:00:00Z" ],
      "FDA-2026-D-11783" => [ "single_source", "D4", "2026-12-29T04:59:59Z" ]
    )
  end
end
