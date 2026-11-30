require "rails_helper"

RSpec.describe Dockets::DeadlinePolicy do
  def self.utc(text)
    Time.iso8601(text)
  end

  def self.link(claim_id, source, closes_at, precision: "instant", starts_at: nil, withdrawn: false, gone: false, duplicate_posting: false)
    Dockets::DeadlinePolicy::Link.new(
      claim_id: claim_id,
      source: source,
      starts_at: starts_at && utc(starts_at),
      closes_at: closes_at && utc(closes_at),
      precision: closes_at && precision,
      withdrawn: withdrawn,
      gone: gone,
      duplicate_posting: duplicate_posting
    )
  end

  def self.result(status, rule, plan = nil, set_asides: {})
    claim_id, closes_at, precision = plan
    Dockets::DeadlinePolicy::Result.new(
      status: status,
      rule: rule,
      plan_claim_id: claim_id,
      plan_closes_at: closes_at && utc(closes_at),
      plan_precision: precision,
      set_asides: set_asides
    )
  end

  rows = [
    {
      name: "S1 sets aside a claim a complete sweep no longer returns (illustrative dates)",
      now: "2026-11-28T23:00:00Z",
      links: [
        link("CMS-2026-3533-0002", "regulations_gov", "2026-12-16T04:59:59Z"),
        link("CMS-2026-3533-0003", "regulations_gov", "2026-12-10T04:59:59Z", gone: true)
      ],
      expected: result("single_source", "D4", [ "CMS-2026-3533-0002", "2026-12-16T04:59:59Z", "instant" ], set_asides: { "CMS-2026-3533-0003" => "gone" })
    },
    {
      name: "S2 sets aside a withdrawn posting of 2026-21891 (illustrative dates)",
      now: "2026-11-28T23:00:00Z",
      links: [
        link("2026-21891", "federal_register", "2026-12-23T04:59:59Z", precision: "day"),
        link("rg-2026-21891-withdrawn", "regulations_gov", "2026-12-20T04:59:59Z", withdrawn: true)
      ],
      expected: result("single_source", "D4", [ "2026-21891", "2026-12-23T04:59:59Z", "day" ], set_asides: { "rg-2026-21891-withdrawn" => "withdrawn" })
    },
    {
      name: "S3 sets aside the CMS_FRDOC_0001 copy of 2026-21151 linked into CMS-2026-3763 (illustrative dates)",
      now: "2026-11-28T23:00:00Z",
      links: [
        link("CMS-2026-3763-0001", "regulations_gov", "2026-12-30T04:59:59Z"),
        link("CMS_FRDOC_0001-2026-21151", "regulations_gov", "2026-12-30T04:59:59Z", duplicate_posting: true)
      ],
      expected: result("single_source", "D4", [ "CMS-2026-3763-0001", "2026-12-30T04:59:59Z", "instant" ], set_asides: { "CMS_FRDOC_0001-2026-21151" => "duplicate_posting" })
    },
    {
      name: "S4 sets aside extension requests with no end date, and D1 finds nothing usable",
      now: "2026-11-27T20:20:00Z",
      links: [
        link("FDA-2026-D-11783-0005", "regulations_gov", nil),
        link("FDA-2026-D-11783-0006", "regulations_gov", nil)
      ],
      expected: result("no_date", "D1", set_asides: { "FDA-2026-D-11783-0005" => "no_end_date", "FDA-2026-D-11783-0006" => "no_end_date" })
    },
    {
      name: "S5 sets aside -0009, which ends before it starts",
      now: "2026-11-27T20:20:00Z",
      links: [
        link("FDA-2026-D-11783-0009", "regulations_gov", "2026-10-29T03:59:59Z", starts_at: "2026-11-27T05:00:00Z"),
        link("FDA-2026-D-11783-0002", "regulations_gov", "2026-12-29T04:59:59Z")
      ],
      expected: result("single_source", "D4", [ "FDA-2026-D-11783-0002", "2026-12-29T04:59:59Z", "instant" ], set_asides: { "FDA-2026-D-11783-0009" => "ends_before_start" })
    },
    {
      name: "the first matching set-aside wins: gone before no end date",
      now: "2026-11-27T20:20:00Z",
      links: [
        link("FDA-2026-D-11783-0005", "regulations_gov", nil, gone: true),
        link("FDA-2026-D-11783-0002", "regulations_gov", "2026-12-29T04:59:59Z")
      ],
      expected: result("single_source", "D4", [ "FDA-2026-D-11783-0002", "2026-12-29T04:59:59Z", "instant" ], set_asides: { "FDA-2026-D-11783-0005" => "gone" })
    },
    {
      name: "D2 closes FDA-2026-D-11783 after its last date and plans against the latest",
      now: "2026-12-30T12:00:00Z",
      links: [
        link("fr-notice-for-0001", "federal_register", "2026-11-28T04:59:59Z", precision: "day"),
        link("FDA-2026-D-11783-0001", "regulations_gov", "2026-11-28T04:59:59Z"),
        link("FDA-2026-D-11783-0002", "regulations_gov", "2026-12-29T04:59:59Z")
      ],
      expected: result("closed", "D2", [ "FDA-2026-D-11783-0002", "2026-12-29T04:59:59Z", "instant" ])
    },
    {
      name: "D2 boundary: a closing time equal to now has passed",
      now: "2026-12-29T04:59:59Z",
      links: [
        link("FDA-2026-D-11783-0001", "regulations_gov", "2026-11-28T04:59:59Z"),
        link("FDA-2026-D-11783-0002", "regulations_gov", "2026-12-29T04:59:59Z")
      ],
      expected: result("closed", "D2", [ "FDA-2026-D-11783-0002", "2026-12-29T04:59:59Z", "instant" ])
    },
    {
      name: "D4: after midnight only -0002's Regulations.gov date is still ahead",
      now: "2026-11-28T05:00:00Z",
      links: [
        link("fr-notice-for-0001", "federal_register", "2026-11-28T04:59:59Z", precision: "day"),
        link("FDA-2026-D-11783-0001", "regulations_gov", "2026-11-28T04:59:59Z"),
        link("FDA-2026-D-11783-0002", "regulations_gov", "2026-12-29T04:59:59Z")
      ],
      expected: result("single_source", "D4", [ "FDA-2026-D-11783-0002", "2026-12-29T04:59:59Z", "instant" ])
    },
    {
      name: "D4: a Federal Register notice waiting for Regulations.gov",
      now: "2026-11-28T23:00:00Z",
      links: [ link("2026-21420", "federal_register", "2026-12-15T22:00:00Z") ],
      expected: result("single_source", "D4", [ "2026-21420", "2026-12-15T22:00:00Z", "instant" ])
    },
    {
      name: "D5 and the D3 tie: dateless 2026-21954 meets its docket at 11:59:59 p.m. Eastern, and the Federal Register is the plan",
      now: "2026-11-26T15:00:00Z",
      links: [
        link("rg-for-2026-21954", "regulations_gov", "2026-11-28T04:59:59Z"),
        link("2026-21954", "federal_register", "2026-11-28T04:59:59Z", precision: "day")
      ],
      expected: result("agreed", "D5", [ "2026-21954", "2026-11-28T04:59:59Z", "day" ])
    },
    {
      name: "D6: 2026-21420 prints 5 p.m. on December 15 and CMS-2026-3533-0002 closes at 11:59:59 p.m.",
      now: "2026-11-28T23:00:00Z",
      links: [
        link("CMS-2026-3533-0002", "regulations_gov", "2026-12-16T04:59:59Z"),
        link("2026-21420", "federal_register", "2026-12-15T22:00:00Z")
      ],
      expected: result("hour_differs", "D6", [ "2026-21420", "2026-12-15T22:00:00Z", "instant" ])
    },
    {
      name: "D6: a Regulations.gov instant earlier than the Federal Register's is the plan (injected)",
      now: "2026-11-28T23:00:00Z",
      links: [
        link("CMS-2026-3533-0002", "regulations_gov", "2026-12-15T21:00:00Z"),
        link("2026-21420", "federal_register", "2026-12-15T22:00:00Z")
      ],
      expected: result("hour_differs", "D6", [ "CMS-2026-3533-0002", "2026-12-15T21:00:00Z", "instant" ])
    },
    {
      name: "D2 tie: among the latest past instants the Federal Register is the plan, whatever the claim ids (injected)",
      now: "2026-12-30T12:00:00Z",
      links: [
        link("a-regulations-gov-claim", "regulations_gov", "2026-12-29T04:59:59Z"),
        link("z-federal-register-claim", "federal_register", "2026-12-29T04:59:59Z", precision: "day")
      ],
      expected: result("closed", "D2", [ "z-federal-register-claim", "2026-12-29T04:59:59Z", "day" ])
    },
    {
      name: "D3 tie within one source: the lower claim id is the plan (injected)",
      now: "2026-11-28T23:00:00Z",
      links: [
        link("CMS-2026-3533-0007", "regulations_gov", "2026-12-16T04:59:59Z"),
        link("CMS-2026-3533-0002", "regulations_gov", "2026-12-16T04:59:59Z")
      ],
      expected: result("single_source", "D4", [ "CMS-2026-3533-0002", "2026-12-16T04:59:59Z", "instant" ])
    },
    {
      name: "D7: FDA-2026-D-11783 at 3:20 p.m. Eastern on November 27",
      now: "2026-11-27T20:20:00Z",
      links: [
        link("fr-notice-for-0001", "federal_register", "2026-11-28T04:59:59Z", precision: "day"),
        link("FDA-2026-D-11783-0001", "regulations_gov", "2026-11-28T04:59:59Z"),
        link("FDA-2026-D-11783-0002", "regulations_gov", "2026-12-29T04:59:59Z"),
        link("FDA-2026-D-11783-0005", "regulations_gov", nil),
        link("FDA-2026-D-11783-0006", "regulations_gov", nil),
        link("FDA-2026-D-11783-0009", "regulations_gov", "2026-10-29T03:59:59Z", starts_at: "2026-11-27T05:00:00Z")
      ],
      expected: result("conflict", "D7", [ "fr-notice-for-0001", "2026-11-28T04:59:59Z", "day" ], set_asides: {
        "FDA-2026-D-11783-0005" => "no_end_date",
        "FDA-2026-D-11783-0006" => "no_end_date",
        "FDA-2026-D-11783-0009" => "ends_before_start"
      })
    }
  ]

  rows.each_with_index do |row, index|
    it row[:name] do
      expect(described_class.call(row[:links], now: utc(row[:now]))).to eq(row[:expected])
    end

    it "#{row[:name]}, with the links reversed and shuffled" do
      reordered = [ row[:links].reverse, row[:links].shuffle(random: Random.new(index)) ]

      reordered.each do |links|
        expect(described_class.call(links, now: utc(row[:now]))).to eq(row[:expected])
      end
    end
  end

  def utc(text)
    self.class.utc(text)
  end
end
