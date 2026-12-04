require "rails_helper"
require "rake"

RSpec.describe "sources:reparse" do
  before(:all) { Rails.application.load_tasks unless Rake::Task.task_defined?("sources:reparse") }

  let(:task) { Rake::Task["sources:reparse"] }
  let(:body) do
    { meta: {}, data: [ { id: "CMS-2026-3533-0002", attributes: {
      agencyId: "CMS", docketId: "CMS-2026-3533", frDocNum: nil, title: "Proposed Rule", documentType: "Proposed Rule",
      commentStartDate: "2026-10-16T04:00:00Z", commentEndDate: "2026-12-16T04:59:59Z", withdrawn: false, lastModifiedDate: "2026-11-20T12:00:00Z"
    } } ] }.to_json
  end

  after { task.reenable }

  def stored(status, body)
    Sources::Fetch.create!(source: "regulations_gov", mode: "window", request_key: "/v4/documents?page%5Bnumber%5D=1", status: status, http_status: 200, body: body, body_sha256: body && Digest::SHA256.hexdigest(body), fetched_at: Time.utc(2026, 11, 28, 22, 37))
  end

  it "applies a kept body again as a new fetch that names the old one and keeps its read time" do
    travel_to(Time.utc(2026, 11, 28, 23))
    original = stored("ok", body)
    Sources::Fetch.where(id: original.id).update_all(status: "malformed")

    expect { task.invoke(original.id.to_s) }.to output("Fetch #{original.id + 1} reparsed fetch #{original.id}: ok, 1 applied.\n").to_stdout

    reparsed = Sources::Fetch.last
    expect(reparsed).to have_attributes(replayed_from_id: original.id, status: "ok", fetched_at: original.fetched_at, body: body, request_key: original.request_key)
    expect(Dockets::Claim.pluck(:source_id, :fetch_id)).to eq([ [ "CMS-2026-3533-0002", reparsed.id ] ])
  end

  it "marks the new fetch malformed when the kept body still does not parse" do
    original = stored("ok", '{"data":null,"meta":{}}')
    Sources::Fetch.where(id: original.id).update_all(status: "malformed")

    expect { task.invoke(original.id.to_s) }.to output("Fetch #{original.id + 1} reparsed fetch #{original.id}: malformed, 0 applied.\n").to_stdout

    expect(Sources::Fetch.last).to have_attributes(replayed_from_id: original.id, status: "malformed", applied_at: nil)
    expect(Dockets::Claim.count).to eq(0)
  end

  it "refuses a fetch that kept no body" do
    original = stored("failed", nil)

    expect { task.invoke(original.id.to_s) }.to raise_error(SystemExit).and output("Fetch #{original.id} kept no body to reparse.\n").to_stderr
  end
end
