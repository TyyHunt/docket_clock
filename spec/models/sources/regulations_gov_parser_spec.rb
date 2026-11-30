require "rails_helper"

RSpec.describe Sources::RegulationsGovParser do
  def document(id: "CMS-2026-3533-0002", **attributes)
    {
      "id" => id,
      "type" => "documents",
      "attributes" => {
        "agencyId" => "CMS",
        "docketId" => "CMS-2026-3533",
        "frDocNum" => "2026-21420",
        "title" => "Medicare Program; Proposed Rule",
        "documentType" => "Proposed Rule",
        "subtype" => nil,
        "commentStartDate" => "2026-10-16T04:00:00Z",
        "commentEndDate" => "2026-12-16T04:59:59Z",
        "withdrawn" => false,
        "lastModifiedDate" => "2026-11-20T12:00:00Z"
      }.merge(attributes.transform_keys(&:to_s))
    }
  end

  def parse(*documents)
    described_class.call({ "data" => documents, "meta" => { "hasNextPage" => false } }.to_json)
  end

  it "builds a claim from a document, keeping the UTC instant as given" do
    expect(parse(document)).to eq([ Dockets::ClaimData.new(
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
      provider_modified_at: Time.utc(2026, 11, 20, 12)
    ) ])
  end

  it "keeps an end date that falls before the start date, as FDA-2026-D-11783-0009 has" do
    claim = parse(document(id: "FDA-2026-D-11783-0009", commentStartDate: "2026-11-27T05:00:00Z", commentEndDate: "2026-10-29T03:59:59Z")).first

    expect([ claim.starts_at, claim.closes_at ]).to eq([ Time.utc(2026, 11, 27, 5), Time.utc(2026, 10, 29, 3, 59, 59) ])
  end

  it "gives no closing time when commentEndDate is null" do
    expect(parse(document(commentEndDate: nil)).first).to have_attributes(closes_at: nil, closes_precision: nil, closes_raw: nil)
  end

  it "reads a null withdrawn as not withdrawn" do
    expect(parse(document(withdrawn: nil)).first.withdrawn).to be(false)
  end

  it "raises Malformed when the body has no data" do
    expect { described_class.call({ "meta" => {} }.to_json) }.to raise_error(Sources::Malformed, /data/)
  end

  it "raises Malformed when the body has no meta" do
    expect { described_class.call({ "data" => [] }.to_json) }.to raise_error(Sources::Malformed, /meta/)
  end

  it "raises Malformed when a document lacks an attribute the parser reads" do
    bare = document
    bare["attributes"].delete("commentEndDate")

    expect { parse(bare) }.to raise_error(Sources::Malformed, /commentEndDate/)
  end

  it "raises Malformed when a date is not ISO 8601" do
    expect { parse(document(commentEndDate: "12/16/2026")) }.to raise_error(Sources::Malformed)
  end

  it "raises Malformed when data is null" do
    expect { described_class.call({ "data" => nil, "meta" => {} }.to_json) }.to raise_error(Sources::Malformed)
  end

  it "raises Malformed when the body is a list" do
    expect { described_class.call("[]") }.to raise_error(Sources::Malformed)
  end

  it "raises Malformed when a document's id is null" do
    expect { parse(document(id: nil)) }.to raise_error(Sources::Malformed, /id/)
  end

  it "raises Malformed when a document's attributes are null" do
    expect { parse(document.merge("attributes" => nil)) }.to raise_error(Sources::Malformed)
  end

  it "raises Malformed when a document's agencyId is null" do
    expect { parse(document(agencyId: nil)) }.to raise_error(Sources::Malformed, /agencyId/)
  end

  it "raises Malformed when the body is not JSON" do
    expect { described_class.call('{"data": [') }.to raise_error(Sources::Malformed)
  end
end
