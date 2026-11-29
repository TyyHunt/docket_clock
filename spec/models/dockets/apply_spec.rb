require "rails_helper"

RSpec.describe Dockets::Apply do
  let(:fetched_at) { Time.utc(2026, 11, 28, 23) }
  let(:modified_at) { Time.utc(2026, 11, 20, 12) }

  def fetch(at: fetched_at)
    Sources::Fetch.create!(source: "regulations_gov", mode: "window", request_key: "/v4/documents", status: "ok", body: "{}", body_sha256: Digest::SHA256.hexdigest("{}"), fetched_at: at)
  end

  def claim_data(**overrides)
    Dockets::ClaimData.new(**{
      source: "regulations_gov",
      source_id: "CMS-2026-3533-0002",
      agency: "CMS",
      rg_docket_id: "CMS-2026-3533",
      fr_document_number: "2026-21420",
      title: "Medicare Program; Proposed Rule",
      document_type: "Proposed Rule",
      subtype: nil,
      starts_at: Time.utc(2026, 10, 16, 4),
      closes_at: Time.utc(2026, 12, 16, 4, 59, 59),
      closes_precision: "instant",
      closes_raw: "2026-12-16T04:59:59Z",
      closes_note: nil,
      withdrawn: false,
      provider_modified_at: modified_at
    }.merge(overrides))
  end

  def stored(source_id = "CMS-2026-3533-0002")
    Dockets::Claim.find_by!(source: "regulations_gov", source_id: source_id)
  end

  it "inserts a new claim with its version pair and fetch" do
    read = fetch
    result = Dockets.apply(read, [ claim_data ])

    expect(result.applied).to eq([ stored.id ])
    expect(stored).to have_attributes(provider_modified_at: modified_at, fetched_at: fetched_at, fetch_id: read.id, title: "Medicare Program; Proposed Rule")
  end

  it "adds no rows when the same read is applied twice" do
    read = fetch
    Dockets.apply(read, [ claim_data ])

    expect(Dockets.apply(read, [ claim_data ])).to eq(described_class::Result.new(applied: [], unchanged: 1, refused: 0))
    expect(Dockets::Claim.count).to eq(1)
  end

  it "refuses an older read" do
    Dockets.apply(fetch, [ claim_data(provider_modified_at: modified_at + 1.day, title: "Newer"), claim_data(source_id: "CMS-2026-3533-0005") ])

    result = Dockets.apply(fetch(at: fetched_at + 1.hour), [ claim_data(title: "Older"), claim_data(source_id: "CMS-2026-3533-0005") ])

    expect(result.refused).to eq(1)
    expect(stored.title).to eq("Newer")
  end

  it "applies the same modify time from a newer fetch" do
    Dockets.apply(fetch, [ claim_data(title: "Before a silent edit") ])

    result = Dockets.apply(fetch(at: fetched_at + 1.hour), [ claim_data(title: "After a silent edit") ])

    expect(result.applied).to eq([ stored.id ])
    expect(stored).to have_attributes(title: "After a silent edit", fetched_at: fetched_at + 1.hour)
  end

  it "keeps the newest copy when a record repeats inside one batch" do
    Dockets.apply(fetch, [ claim_data(title: "Second", provider_modified_at: modified_at + 1.hour), claim_data(title: "First") ])

    expect(Dockets::Claim.count).to eq(1)
    expect(stored.title).to eq("Second")
  end

  it "marks a response regressed when every stored match is older, and applies nothing" do
    Dockets.apply(fetch, [ claim_data(provider_modified_at: modified_at + 1.day) ])
    stale = fetch(at: fetched_at + 1.hour)

    Dockets.apply(stale, [ claim_data, claim_data(source_id: "CMS-2026-3533-0005") ])

    expect(stale.reload.status).to eq("regressed")
    expect(Dockets::Claim.count).to eq(1)
  end

  it "applies a mixed response record by record" do
    Dockets.apply(fetch, [ claim_data(provider_modified_at: modified_at + 1.day, title: "Kept"), claim_data(source_id: "CMS-2026-3533-0005", title: "Old") ])
    mixed = fetch(at: fetched_at + 1.hour)

    result = Dockets.apply(mixed, [ claim_data(title: "Stale"), claim_data(source_id: "CMS-2026-3533-0005", title: "New", provider_modified_at: modified_at + 2.days) ])

    expect(mixed.reload.status).to eq("ok")
    expect(result).to have_attributes(applied: [ stored("CMS-2026-3533-0005").id ], refused: 1)
    expect([ stored.title, stored("CMS-2026-3533-0005").title ]).to eq([ "Kept", "New" ])
  end

  it "clamps a modify time later than the fetch to the fetch time" do
    Dockets.apply(fetch, [ claim_data(provider_modified_at: fetched_at + 1.hour) ])

    expect(stored.provider_modified_at).to eq(fetched_at)
  end

  it "uses the fetch time when the provider gives no modify time" do
    Dockets.apply(fetch, [ claim_data(provider_modified_at: nil) ])

    expect(stored.provider_modified_at).to eq(fetched_at)
  end

  describe "placing claims on dockets" do
    before { travel_to(fetched_at) }

    def docket
      Dockets::Docket.find_by!(key: "CMS-2026-3533")
    end

    def last_event
      Dockets::Event.order(:id).last
    end

    it "opens the docket a Regulations.gov claim names and links the claim to it" do
      Dockets.apply(fetch, [ claim_data ])

      expect(docket).to have_attributes(agency: "CMS", title: "Medicare Program; Proposed Rule", status: "single_source", rule: "D4", plan_claim_id: stored.id, plan_closes_at: Time.utc(2026, 12, 16, 4, 59, 59), plan_precision: "instant", evaluated_at: fetched_at)
      expect(Dockets::DocketClaim.where(docket_id: docket.id).pluck(:claim_id, :link_method)).to eq([ [ stored.id, "rg_docket" ] ])
    end

    it "writes docket.opened with the docket's state and no previous state" do
      Dockets.apply(fetch, [ claim_data ])

      expect(Dockets::Event.where(docket_id: docket.id).pluck(:kind, :occurred_at, :payload)).to eq([ [ "docket.opened", fetched_at, {
        "docket" => { "key" => "CMS-2026-3533", "agency" => "CMS", "title" => "Medicare Program; Proposed Rule", "status" => "single_source", "rule" => "D4", "plan_closes_at" => "2026-12-16T04:59:59Z", "plan_precision" => "instant" },
        "previous" => { "status" => nil, "plan_closes_at" => nil }
      } ] ])
    end

    it "writes no event when a newer read leaves the docket as it was" do
      Dockets.apply(fetch, [ claim_data ])
      Dockets.apply(fetch(at: fetched_at + 1.hour), [ claim_data ])

      expect(Dockets::Event.pluck(:kind)).to eq([ "docket.opened" ])
    end

    it "writes docket.deadline_changed with the previous instant when the plan moves" do
      Dockets.apply(fetch, [ claim_data ])
      Dockets.apply(fetch(at: fetched_at + 1.hour), [ claim_data(closes_at: Time.utc(2026, 12, 23, 4, 59, 59), provider_modified_at: modified_at + 1.day) ])

      expect(last_event.kind).to eq("docket.deadline_changed")
      expect(last_event.payload).to include(
        "docket" => include("plan_closes_at" => "2026-12-23T04:59:59Z"),
        "previous" => { "status" => "single_source", "plan_closes_at" => "2026-12-16T04:59:59Z" }
      )
    end

    it "writes docket.deadline_changed when the status and the instant both change" do
      Dockets.apply(fetch, [ claim_data(closes_at: nil, closes_precision: nil, closes_raw: nil) ])
      Dockets.apply(fetch(at: fetched_at + 1.hour), [ claim_data(provider_modified_at: modified_at + 1.day) ])

      expect(last_event.kind).to eq("docket.deadline_changed")
      expect(last_event.payload["previous"]).to eq("status" => "no_date", "plan_closes_at" => nil)
    end

    it "writes docket.status_changed when the demo clock passes the only deadline" do
      Dockets.apply(fetch, [ claim_data ])
      Dockets::Setting.create!(demo_clock: Time.utc(2026, 12, 16, 5))
      Dockets.apply(fetch(at: fetched_at + 1.hour), [ claim_data ])

      expect(last_event.kind).to eq("docket.status_changed")
      expect(last_event.payload).to include(
        "docket" => include("status" => "closed", "rule" => "D2", "plan_closes_at" => "2026-12-16T04:59:59Z"),
        "previous" => { "status" => "single_source", "plan_closes_at" => "2026-12-16T04:59:59Z" }
      )
    end

    it "records why a link is set aside" do
      Dockets.apply(fetch, [ claim_data(closes_at: nil, closes_precision: nil, closes_raw: nil) ])

      expect(Dockets::DocketClaim.pluck(:set_aside_reason)).to eq([ "no_end_date" ])
      expect(docket).to have_attributes(status: "no_date", rule: "D1")
    end

    it "clears the set-aside reason when a newer read gives an end date" do
      Dockets.apply(fetch, [ claim_data(closes_at: nil, closes_precision: nil, closes_raw: nil) ])
      Dockets.apply(fetch(at: fetched_at + 1.hour), [ claim_data(provider_modified_at: modified_at + 1.day) ])

      expect(Dockets::DocketClaim.pluck(:set_aside_reason)).to eq([ nil ])
    end

    it "leaves a Federal Register claim unplaced when no docket holds its number" do
      Dockets.apply(fetch, [ claim_data(source: "federal_register", source_id: "2026-21420", rg_docket_id: nil) ])

      expect(Dockets::Docket.count).to eq(0)
    end
  end
end
