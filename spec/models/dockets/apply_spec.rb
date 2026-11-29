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

  it "adds no rows when the same body is applied again from a second fetch row" do
    Dockets.apply(fetch, [ claim_data ])

    expect(Dockets.apply(fetch, [ claim_data ])).to eq(described_class::Result.new(applied: [], unchanged: 1, refused: 0))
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

    expect(stale.reload).to have_attributes(status: "regressed", applied_at: nil)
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

  it "records when the fetch was applied and what it held" do
    travel_to(fetched_at + 2.hours)
    Dockets.apply(fetch, [ claim_data, claim_data(source_id: "CMS-2026-3533-0006", provider_modified_at: modified_at + 1.day) ])
    read = fetch

    Dockets.apply(read, [ claim_data, claim_data(source_id: "CMS-2026-3533-0005"), claim_data(source_id: "CMS-2026-3533-0005"), claim_data(source_id: "CMS-2026-3533-0006") ])

    expect(read.reload).to have_attributes(applied_at: fetched_at + 2.hours, records_seen: 4, records_applied: 1, records_unchanged: 1, records_refused: 1)
  end

  it "applies a response with no documents" do
    read = fetch

    expect(Dockets.apply(read, [])).to eq(described_class::Result.new(applied: [], unchanged: 0, refused: 0))
    expect(read.reload.applied_at).to be_present
  end

  describe "placing claims on dockets" do
    before { travel_to(fetched_at) }

    def docket
      Dockets::Docket.find_by!(key: "CMS-2026-3533")
    end

    def last_event
      Dockets::Event.order(:id).last
    end

    def links
      Dockets::DocketClaim.where(docket_id: docket.id).map { |link| [ link.claim.source, link.link_method ] }
    end

    def federal_register_claim(**overrides)
      claim_data(**{
        source: "federal_register",
        source_id: "2026-21420",
        rg_docket_id: nil,
        starts_at: nil,
        closes_at: Time.utc(2026, 12, 15, 22),
        closes_raw: "2026-12-15\nno later than 5 p.m. Eastern Standard Time on December 15, 2026.",
        provider_modified_at: nil
      }.merge(overrides))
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

    it "keys a catch-all docket's copy by the docket and its Federal Register number" do
      Dockets.apply(fetch, [ claim_data(source_id: "CMS_FRDOC_0001-0001", rg_docket_id: "CMS_FRDOC_0001", fr_document_number: "2026-21151") ])

      expect(Dockets::Docket.pluck(:key)).to eq([ "CMS_FRDOC_0001:2026-21151" ])
    end

    it "leaves a catch-all copy with no Federal Register number unplaced" do
      Dockets.apply(fetch, [ claim_data(source_id: "CMS_FRDOC_0001-0001", rg_docket_id: "CMS_FRDOC_0001", fr_document_number: nil) ])

      expect(Dockets::Docket.count).to eq(0)
    end

    it "links a Federal Register claim to the docket holding its number and plans against its hour" do
      Dockets.apply(fetch, [ claim_data ])
      Dockets.apply(fetch(at: fetched_at + 1.hour), [ federal_register_claim ])

      expect(links).to contain_exactly([ "regulations_gov", "rg_docket" ], [ "federal_register", "fr_doc_num" ])
      expect(docket).to have_attributes(status: "hour_differs", rule: "D6", plan_closes_at: Time.utc(2026, 12, 15, 22))
      expect(last_event.kind).to eq("docket.deadline_changed")
    end

    it "links a waiting Federal Register claim when a claim naming its number opens the docket" do
      Dockets.apply(fetch, [ federal_register_claim ])
      Dockets.apply(fetch(at: fetched_at + 1.hour), [ claim_data ])

      expect(links).to contain_exactly([ "regulations_gov", "rg_docket" ], [ "federal_register", "fr_doc_num" ])
      expect(Dockets::Event.pluck(:kind, :payload).map { |kind, payload| [ kind, payload.dig("docket", "status") ] }).to eq([ [ "docket.opened", "hour_differs" ] ])
    end

    it "links a Federal Register claim to every docket holding its number" do
      Dockets.apply(fetch, [
        claim_data(source_id: "CMS-2026-1111-0001", rg_docket_id: "CMS-2026-1111", fr_document_number: "2026-19913"),
        claim_data(source_id: "CMS-2026-2222-0001", rg_docket_id: "CMS-2026-2222", fr_document_number: "2026-19913")
      ])
      Dockets.apply(fetch(at: fetched_at + 1.hour), [ federal_register_claim(source_id: "2026-19913", fr_document_number: "2026-19913") ])

      expect(Dockets::Docket.where(id: Dockets::DocketClaim.where(link_method: "fr_doc_num").select(:docket_id)).pluck(:key)).to contain_exactly("CMS-2026-1111", "CMS-2026-2222")
    end

    it "evaluates a docket once when several claims in one batch join it" do
      Dockets.apply(fetch, [ claim_data, claim_data(source_id: "CMS-2026-3533-0005") ])

      expect(Dockets::Event.count).to eq(1)
    end

    it "leaves a Regulations.gov claim with no docket id unplaced" do
      Dockets.apply(fetch, [ claim_data(rg_docket_id: nil) ])

      expect(Dockets::Docket.count).to eq(0)
    end

    it "leaves a Federal Register claim unplaced when no docket holds its number" do
      Dockets.apply(fetch, [ claim_data(source: "federal_register", source_id: "2026-21420", rg_docket_id: nil) ])

      expect(Dockets::Docket.count).to eq(0)
    end
  end
end
