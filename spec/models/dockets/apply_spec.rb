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
    Dockets.apply(read, [ claim_data ])

    expect(read.records_applied).to eq(1)
    expect(stored).to have_attributes(provider_modified_at: modified_at, fetched_at: fetched_at, fetch_id: read.id, title: "Medicare Program; Proposed Rule")
  end

  it "adds no rows when the same body is applied again from a second fetch row" do
    Dockets.apply(fetch, [ claim_data ])
    again = fetch

    Dockets.apply(again, [ claim_data ])

    expect(again).to have_attributes(records_applied: 0, records_unchanged: 1, records_refused: 0)
    expect(Dockets::Claim.count).to eq(1)
  end

  it "counts a claim as unchanged when its body is applied again, though the provider and the clock stamp nanoseconds" do
    nanoseconds = Rational(123_456_789, 1_000_000_000)
    stamped = claim_data(provider_modified_at: modified_at + nanoseconds)
    Dockets.apply(fetch(at: fetched_at + nanoseconds), [ stamped ])
    again = fetch(at: fetched_at + nanoseconds)

    Dockets.apply(again, [ stamped ])

    expect(again).to have_attributes(records_applied: 0, records_unchanged: 1, records_refused: 0)
  end

  it "refuses an older read" do
    Dockets.apply(fetch, [ claim_data(provider_modified_at: modified_at + 1.day, title: "Newer"), claim_data(source_id: "CMS-2026-3533-0005") ])

    older = fetch(at: fetched_at + 1.hour)
    Dockets.apply(older, [ claim_data(title: "Older"), claim_data(source_id: "CMS-2026-3533-0005") ])

    expect(older.records_refused).to eq(1)
    expect(stored.title).to eq("Newer")
  end

  it "applies the same modify time from a newer fetch" do
    Dockets.apply(fetch, [ claim_data(title: "Before a silent edit") ])

    newer = fetch(at: fetched_at + 1.hour)
    Dockets.apply(newer, [ claim_data(title: "After a silent edit") ])

    expect(newer.records_applied).to eq(1)
    expect(stored).to have_attributes(title: "After a silent edit", fetched_at: fetched_at + 1.hour)
  end

  it "keeps the newest copy when a record repeats inside one batch, wherever it sits" do
    Dockets.apply(fetch, [
      claim_data(title: "Oldest"),
      claim_data(title: "Newest", provider_modified_at: modified_at + 2.hours),
      claim_data(title: "Middle", provider_modified_at: modified_at + 1.hour)
    ])

    expect(Dockets::Claim.count).to eq(1)
    expect(stored.title).to eq("Newest")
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

    Dockets.apply(mixed, [ claim_data(title: "Stale"), claim_data(source_id: "CMS-2026-3533-0005", title: "New", provider_modified_at: modified_at + 2.days) ])

    expect(mixed.reload).to have_attributes(status: "ok", records_applied: 1, records_refused: 1)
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

    Dockets.apply(read, [])

    expect(read.reload).to have_attributes(applied_at: be_present, records_seen: 0, records_applied: 0)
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
        "docket" => { "key" => "CMS-2026-3533", "agency" => "CMS", "title" => "Medicare Program; Proposed Rule", "status" => "single_source", "rule" => "D4", "plan_closes_at" => "2026-12-16T04:59:59Z", "plan_precision" => "instant", "retired_into" => nil },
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

    it "writes docket.status_changed when a read of its claim after the deadline closes the docket" do
      Dockets.apply(fetch, [ claim_data ])
      Dockets::Setting.create!(demo_clock: Time.utc(2026, 12, 16, 5))
      Dockets.apply(fetch(at: fetched_at + 1.hour), [ claim_data ])

      expect(last_event.kind).to eq("docket.status_changed")
      expect(last_event.payload).to include(
        "docket" => include("status" => "closed", "rule" => "D2", "plan_closes_at" => "2026-12-16T04:59:59Z"),
        "previous" => { "status" => "single_source", "plan_closes_at" => "2026-12-16T04:59:59Z" }
      )
    end

    it "closes a docket whose deadline has passed when any later fetch applies, though none of its claims was read" do
      Dockets.apply(fetch, [ claim_data ])
      travel_to(Time.utc(2026, 12, 16, 5))

      Dockets.apply(fetch(at: Time.utc(2026, 12, 16, 5)), [])

      expect(docket).to have_attributes(status: "closed", rule: "D2", evaluated_at: Time.utc(2026, 12, 16, 5))
      expect(last_event.kind).to eq("docket.status_changed")
    end

    it "does not evaluate a closed docket again" do
      Dockets.apply(fetch, [ claim_data ])
      travel_to(Time.utc(2026, 12, 16, 5))
      Dockets.apply(fetch(at: Time.utc(2026, 12, 16, 5)), [])
      travel_to(Time.utc(2026, 12, 17, 5))

      Dockets.apply(fetch(at: Time.utc(2026, 12, 17, 5)), [])

      expect(docket.evaluated_at).to eq(Time.utc(2026, 12, 16, 5))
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

    it "drops a Federal Register link when the Regulations.gov claim's number is corrected" do
      superseded = federal_register_claim(source_id: "2026-21402", fr_document_number: "2026-21402", closes_at: Time.utc(2026, 12, 1, 22))
      Dockets.apply(fetch, [ claim_data(fr_document_number: "2026-21402") ])
      Dockets.apply(fetch(at: fetched_at + 1.hour), [ superseded ])
      Dockets.apply(fetch(at: fetched_at + 2.hours), [ claim_data(provider_modified_at: modified_at + 1.day) ])

      Dockets.apply(fetch(at: fetched_at + 3.hours), [ superseded, federal_register_claim ])

      expect(Dockets::DocketClaim.where(docket_id: docket.id).map { |link| [ link.claim.source_id, link.link_method ] })
        .to contain_exactly([ "CMS-2026-3533-0002", "rg_docket" ], [ "2026-21420", "fr_doc_num" ])
      expect(docket).to have_attributes(status: "hour_differs", rule: "D6", plan_closes_at: Time.utc(2026, 12, 15, 22))
    end

    it "moves a catch-all copy whose number is corrected to its new docket and re-plans the old one" do
      Dockets.apply(fetch, [ claim_data(source_id: "CMS_FRDOC_0001-0001", rg_docket_id: "CMS_FRDOC_0001", fr_document_number: "2026-21402") ])

      Dockets.apply(fetch(at: fetched_at + 1.hour), [ claim_data(source_id: "CMS_FRDOC_0001-0001", rg_docket_id: "CMS_FRDOC_0001", fr_document_number: "2026-21420", provider_modified_at: modified_at + 1.day) ])

      expect(Dockets::Docket.order(:key).pluck(:key, :status)).to eq([ [ "CMS_FRDOC_0001:2026-21402", "no_date" ], [ "CMS_FRDOC_0001:2026-21420", "single_source" ] ])
      expect(Dockets::DocketClaim.joins("JOIN dockets ON dockets.id = docket_claims.docket_id").pluck("dockets.key")).to eq([ "CMS_FRDOC_0001:2026-21420" ])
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

  describe "replanning every docket at the clock" do
    before do
      travel_to(fetched_at)
      Dockets.apply(fetch, [ claim_data ])
      Dockets.apply(fetch, [ claim_data(source: "federal_register", source_id: "2026-21420", rg_docket_id: nil, starts_at: nil, closes_at: Time.utc(2026, 12, 15, 22), provider_modified_at: nil) ])
      Dockets.apply(fetch, [ claim_data(source_id: "CMS-2026-3700-0001", rg_docket_id: "CMS-2026-3700", fr_document_number: nil, closes_at: Time.utc(2027, 1, 5, 4, 59, 59)) ])
    end

    def docket(key = "CMS-2026-3533")
      Dockets::Docket.find_by!(key: key)
    end

    it "plans each docket again at the clock, and records an event only where the plan or status changed" do
      last = Dockets::Event.maximum(:id)
      travel_to(Time.utc(2026, 12, 15, 23))

      Dockets.replan

      expect(docket).to have_attributes(status: "single_source", rule: "D4", plan_closes_at: Time.utc(2026, 12, 16, 4, 59, 59), evaluated_at: Time.utc(2026, 12, 15, 23))
      expect(docket("CMS-2026-3700").evaluated_at).to eq(Time.utc(2026, 12, 15, 23))
      expect(Dockets::Event.where("id > ?", last).pluck(:kind, :docket_id, :occurred_at)).to eq([ [ "docket.deadline_changed", docket.id, Time.utc(2026, 12, 15, 23) ] ])
    end

    it "plans each docket again when the clock moves back" do
      travel_to(Time.utc(2026, 12, 15, 23))
      Dockets.replan
      travel_to(fetched_at)

      Dockets.replan

      expect(docket).to have_attributes(status: "hour_differs", rule: "D6", plan_closes_at: Time.utc(2026, 12, 15, 22))
    end

    it "leaves a retired docket alone" do
      retired = Dockets::Docket.create!(key: "CMS_FRDOC_0001:2026-21420", agency: "CMS", title: "Medicare Program; Proposed Rule", status: "retired", rule: "D1", retired_into_id: docket.id)

      Dockets.replan

      expect(retired.reload).to have_attributes(status: "retired", evaluated_at: nil)
    end
  end

  describe "sweeps, windows, backfill and catch-all copies" do
    before { travel_to(fetched_at) }

    def docket(key = "CMS-2026-3533")
      Dockets::Docket.find_by!(key: key)
    end

    def links(key = "CMS-2026-3533")
      Dockets::DocketClaim.where(docket_id: docket(key).id).map { |link| [ link.claim.source_id, link.link_method, link.set_aside_reason ] }.sort
    end

    it "lists the Federal Register numbers open dockets cite that no Federal Register claim holds, sorted" do
      Dockets.apply(fetch, [ claim_data(fr_document_number: "2026-24021"), claim_data(source_id: "CMS-2026-3533-0005", fr_document_number: "2026-21420") ])
      Dockets.apply(fetch, [ claim_data(source_id: "CMS-2026-3700-0001", rg_docket_id: "CMS-2026-3700", fr_document_number: "2026-11111", closes_at: Time.utc(2026, 11, 1)) ])
      Dockets.apply(fetch, [ claim_data(source_id: "CMS-2026-3800-0001", rg_docket_id: "CMS-2026-3800", fr_document_number: "2026-19913") ])
      Dockets.apply(fetch, [ claim_data(source: "federal_register", source_id: "2026-21420", rg_docket_id: nil) ])

      expect(Dockets.missing_fr_numbers).to eq(%w[2026-19913 2026-24021])
    end

    it "lists the open dockets a sweep reads, leaving out catch-all dockets" do
      Dockets.apply(fetch, [ claim_data, claim_data(source_id: "CMS_FRDOC_0001-0001", rg_docket_id: "CMS_FRDOC_0001", fr_document_number: "2026-21151") ])
      Dockets.apply(fetch, [ claim_data(source_id: "CMS-2026-3700-0001", rg_docket_id: "CMS-2026-3700", fr_document_number: nil, closes_at: Time.utc(2026, 11, 1)) ])

      expect(Dockets.sweepable).to eq([ "CMS-2026-3533" ])
    end

    it "sets aside a claim a complete sweep of its docket missed as gone, and plans the docket again" do
      Dockets.apply(fetch, [ claim_data, claim_data(source_id: "CMS-2026-3533-0005", closes_at: Time.utc(2026, 12, 21, 4, 59, 59)) ])

      Dockets.sweep_done("CMS-2026-3533", [ "CMS-2026-3533-0005" ])

      expect(stored.gone_at).to eq(fetched_at)
      expect(links).to eq([ [ "CMS-2026-3533-0002", "rg_docket", "gone" ], [ "CMS-2026-3533-0005", "rg_docket", nil ] ])
      expect(docket).to have_attributes(plan_closes_at: Time.utc(2026, 12, 21, 4, 59, 59))
      expect(Dockets::Event.order(:id).last.kind).to eq("docket.deadline_changed")
    end

    it "clears gone when a sweep or a window sees the claim again" do
      Dockets.apply(fetch, [ claim_data, claim_data(source_id: "CMS-2026-3533-0005", closes_at: Time.utc(2026, 12, 21, 4, 59, 59)) ])
      Dockets.sweep_done("CMS-2026-3533", [ "CMS-2026-3533-0005" ])

      Dockets.sweep_done("CMS-2026-3533", [ "CMS-2026-3533-0002", "CMS-2026-3533-0005" ])

      expect(stored.gone_at).to be_nil
      expect(docket.plan_closes_at).to eq(Time.utc(2026, 12, 16, 4, 59, 59))

      Dockets.sweep_done("CMS-2026-3533", [ "CMS-2026-3533-0005" ])
      Dockets.window_done([ "CMS-2026-3533-0002" ])

      expect(stored.gone_at).to be_nil
      expect(links.first).to eq([ "CMS-2026-3533-0002", "rg_docket", nil ])
    end

    it "names the dockets of open claims a complete window missed, so they can be swept" do
      Dockets.apply(fetch, [ claim_data, claim_data(source_id: "CMS-2026-3533-0005") ])
      Dockets.apply(fetch, [ claim_data(source_id: "CMS-2026-3700-0001", rg_docket_id: "CMS-2026-3700", closes_at: Time.utc(2026, 11, 28, 22)) ])
      Dockets.apply(fetch, [ claim_data(source_id: "CMS-2026-3800-0001", rg_docket_id: "CMS-2026-3800", closes_at: nil, closes_precision: nil) ])
      Dockets.apply(fetch, [ claim_data(source_id: "CMS_FRDOC_0001-0001", rg_docket_id: "CMS_FRDOC_0001", fr_document_number: "2026-21151") ])
      Dockets.apply(fetch, [ claim_data(source_id: "CMS-2026-3900-0001", rg_docket_id: "CMS-2026-3900") ])

      expect(Dockets.window_done([ "CMS-2026-3533-0002", "CMS-2026-3900-0001" ])).to eq([ "CMS-2026-3533" ])
    end

    it "closes a docket whose plan has passed, with no new read" do
      Dockets.apply(fetch, [ claim_data ])
      travel_to(Time.utc(2026, 12, 16, 5))

      Dockets.close_passed

      expect(docket).to have_attributes(status: "closed", rule: "D2", evaluated_at: Time.utc(2026, 12, 16, 5))
      expect(Dockets::Event.order(:id).last.kind).to eq("docket.status_changed")
    end

    it "links a catch-all copy of a number a specific docket holds into that docket, set aside as a duplicate posting" do
      Dockets.apply(fetch, [ claim_data ])

      Dockets.apply(fetch, [ claim_data(source_id: "CMS_FRDOC_0001-0001", rg_docket_id: "CMS_FRDOC_0001", closes_at: Time.utc(2026, 12, 9, 4, 59, 59)) ])

      expect(Dockets::Docket.pluck(:key)).to eq([ "CMS-2026-3533" ])
      expect(links).to eq([ [ "CMS-2026-3533-0002", "rg_docket", nil ], [ "CMS_FRDOC_0001-0001", "fr_doc_num", "duplicate_posting" ] ])
      expect(docket.plan_closes_at).to eq(Time.utc(2026, 12, 16, 4, 59, 59))
    end

    it "moves a catch-all copy into the specific docket that later holds its number, and retires the emptied composite docket into it" do
      Dockets.apply(fetch, [ claim_data(source_id: "CMS_FRDOC_0001-0001", rg_docket_id: "CMS_FRDOC_0001", closes_at: Time.utc(2026, 12, 9, 4, 59, 59)) ])
      Dockets.apply(fetch, [ claim_data(source: "federal_register", source_id: "2026-21420", rg_docket_id: nil, closes_at: Time.utc(2026, 12, 15, 22)) ])
      composite = docket("CMS_FRDOC_0001:2026-21420")

      Dockets.apply(fetch, [ claim_data ])

      expect(composite.reload).to have_attributes(status: "retired", retired_into_id: docket.id, plan_closes_at: nil)
      expect(Dockets::DocketClaim.where(docket_id: composite.id)).to be_empty
      expect(links).to eq([ [ "2026-21420", "fr_doc_num", nil ], [ "CMS-2026-3533-0002", "rg_docket", nil ], [ "CMS_FRDOC_0001-0001", "fr_doc_num", "duplicate_posting" ] ])
      retired = Dockets::Event.where(docket_id: composite.id).order(:id).last
      expect(retired.kind).to eq("docket.retired")
      expect(retired.payload["docket"]).to include("status" => "retired", "retired_into" => "CMS-2026-3533")
    end

    it "keeps a catch-all copy linked when the specific docket's cited numbers are checked again" do
      Dockets.apply(fetch, [ claim_data ])
      Dockets.apply(fetch, [ claim_data(source_id: "CMS_FRDOC_0001-0001", rg_docket_id: "CMS_FRDOC_0001") ])

      Dockets.apply(fetch(at: fetched_at + 1.hour), [ claim_data(provider_modified_at: modified_at + 1.day, closes_at: Time.utc(2026, 12, 23, 4, 59, 59)) ])

      expect(links.last).to eq([ "CMS_FRDOC_0001-0001", "fr_doc_num", "duplicate_posting" ])
    end

    it "reopens a retired catch-all docket when the specific docket stops citing its number" do
      copy = claim_data(source_id: "CMS_FRDOC_0001-0001", rg_docket_id: "CMS_FRDOC_0001", closes_at: Time.utc(2026, 12, 9, 4, 59, 59))
      Dockets.apply(fetch, [ copy ])
      Dockets.apply(fetch, [ claim_data ])
      Dockets.apply(fetch(at: fetched_at + 1.hour), [ claim_data(provider_modified_at: modified_at + 1.day, fr_document_number: "2026-21999") ])

      Dockets.apply(fetch(at: fetched_at + 2.hours), [ copy ])

      expect(docket("CMS_FRDOC_0001:2026-21420")).to have_attributes(status: "single_source", retired_into_id: nil, plan_closes_at: Time.utc(2026, 12, 9, 4, 59, 59))
      expect(links("CMS_FRDOC_0001:2026-21420")).to eq([ [ "CMS_FRDOC_0001-0001", "rg_docket", nil ] ])
      expect(links).to eq([ [ "CMS-2026-3533-0002", "rg_docket", nil ] ])
    end

    it "links a Federal Register claim only to dockets whose own claims cite its number, not through a duplicate posting" do
      Dockets.apply(fetch, [ claim_data ])
      Dockets.apply(fetch, [ claim_data(source_id: "CMS_FRDOC_0001-0001", rg_docket_id: "CMS_FRDOC_0001") ])
      Dockets.apply(fetch(at: fetched_at + 1.hour), [ claim_data(provider_modified_at: modified_at + 1.day, fr_document_number: "2026-21999") ])

      Dockets.apply(fetch, [ claim_data(source: "federal_register", source_id: "2026-21420", rg_docket_id: nil, closes_at: Time.utc(2026, 12, 15, 22)) ])

      expect(links.map(&:first)).not_to include("2026-21420")
    end

    it "plans a retired docket never again" do
      Dockets.apply(fetch, [ claim_data(source_id: "CMS_FRDOC_0001-0001", rg_docket_id: "CMS_FRDOC_0001") ])
      Dockets.apply(fetch, [ claim_data ])
      travel_to(Time.utc(2026, 12, 17))

      Dockets.close_passed
      Dockets.replan

      expect(docket("CMS_FRDOC_0001:2026-21420").status).to eq("retired")
    end
  end
end
