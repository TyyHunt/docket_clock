require "rails_helper"

RSpec.describe Sources::FederalRegisterParser do
  def result(**overrides)
    {
      "document_number" => "2026-21420",
      "title" => "Medicare Program; Proposed Rule",
      "type" => "Proposed Rule",
      "agencies" => [
        { "name" => "Health and Human Services Department", "slug" => "health-and-human-services-department" },
        { "name" => "Centers for Medicare & Medicaid Services", "slug" => "centers-for-medicare-medicaid-services" }
      ],
      "comments_close_on" => "2026-12-15",
      "dates" => "no later than 5 p.m. Eastern Standard Time on December 15, 2026."
    }.merge(overrides.transform_keys(&:to_s))
  end

  def parse(*results)
    described_class.call({ "count" => results.size, "results" => results }.to_json)
  end

  it "reads the single document the by-number endpoint returns unwrapped" do
    expect(described_class.call(result.to_json).map(&:source_id)).to eq([ "2026-21420" ])
  end

  it "builds a claim from a result, reading the printed hour" do
    expect(parse(result)).to eq([ Dockets::ClaimData.new(
      source: "federal_register",
      source_id: "2026-21420",
      agency: "CMS",
      rg_docket_id: nil,
      fr_document_number: "2026-21420",
      title: "Medicare Program; Proposed Rule",
      document_type: "Proposed Rule",
      subtype: nil,
      starts_at: nil,
      closes_at: Time.utc(2026, 12, 15, 22),
      closes_precision: "instant",
      closes_raw: "2026-12-15\nno later than 5 p.m. Eastern Standard Time on December 15, 2026.",
      closes_note: nil,
      withdrawn: false,
      provider_modified_at: nil
    ) ])
  end

  it "gives no closing time when comments_close_on is null" do
    expect(parse(result(comments_close_on: nil)).first).to have_attributes(closes_at: nil, closes_precision: nil, closes_raw: nil, closes_note: nil)
  end

  it "skips a document that names no configured agency" do
    expect(parse(result(agencies: [ { "name" => "Health and Human Services Department", "slug" => "health-and-human-services-department" } ]))).to eq([])
  end

  it "raises Malformed when the body has no results" do
    expect { described_class.call({ "count" => 0 }.to_json) }.to raise_error(Sources::Malformed, /results/)
  end

  it "raises Malformed when a result lacks a field the parser reads" do
    expect { parse(result.except("dates")) }.to raise_error(Sources::Malformed, /dates/)
  end

  it "raises Malformed when results is null" do
    expect { described_class.call({ "results" => nil }.to_json) }.to raise_error(Sources::Malformed)
  end

  it "raises Malformed when the body is a list" do
    expect { described_class.call("[]") }.to raise_error(Sources::Malformed)
  end

  { document_number: nil, agencies: nil, comments_close_on: "December 15" }.each do |field, value|
    it "raises Malformed when a result's #{field} is #{value.inspect}" do
      expect { parse(result(field => value)) }.to raise_error(Sources::Malformed)
    end
  end

  it "raises Malformed when the body is not JSON" do
    expect { described_class.call('{"count": 1, "results": [') }.to raise_error(Sources::Malformed)
  end
end
