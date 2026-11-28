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
end
