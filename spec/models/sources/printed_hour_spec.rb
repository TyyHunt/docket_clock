require "rails_helper"

RSpec.describe Sources::PrintedHour do
  rows = [
    { label: "the 5 p.m. sentence in 2026-21420", close_on: "2026-12-15", dates: "no later than 5 p.m. Eastern Standard Time on December 15, 2026.",
      closes_at: Time.utc(2026, 12, 15, 22), precision: "instant", note: nil },
    { label: "2026-21954, which prints no hour", close_on: "2026-11-27", dates: "due by November 27, 2026",
      closes_at: Time.utc(2026, 11, 28, 4, 59, 59), precision: "day", note: nil },
    { label: "a document whose dates field is null", close_on: "2026-12-15", dates: nil,
      closes_at: Time.utc(2026, 12, 16, 4, 59, 59), precision: "day", note: nil },
    { label: "injected: a July date with no hour, in daylight time", close_on: "2026-07-15", dates: "due by July 15, 2026",
      closes_at: Time.utc(2026, 7, 16, 3, 59, 59), precision: "day", note: nil },
    { label: "injected: the day the clocks go back, with no hour", close_on: "2026-11-01", dates: "due by November 1, 2026",
      closes_at: Time.utc(2026, 11, 2, 4, 59, 59), precision: "day", note: nil },
    { label: "injected: midnight", close_on: "2026-12-15", dates: "no later than midnight Eastern Time on December 15, 2026.",
      closes_at: Time.utc(2026, 12, 16, 4, 59, 59), precision: "day", note: "time_not_read" },
    { label: "injected: another time zone", close_on: "2026-12-15", dates: "no later than 5 p.m. Central Time on December 15, 2026.",
      closes_at: Time.utc(2026, 12, 16, 4, 59, 59), precision: "day", note: "time_not_read" },
    { label: "injected: two times", close_on: "2026-12-15", dates: "Mailed comments must arrive by 5 p.m. Eastern Time and electronic comments by 11:59 p.m. Eastern Time on December 15, 2026.",
      closes_at: Time.utc(2026, 12, 16, 4, 59, 59), precision: "day", note: "time_not_read" },
    { label: "injected: daylight-time words on a December date", close_on: "2026-12-15", dates: "no later than 5 p.m. Eastern Daylight Time on December 15, 2026.",
      closes_at: Time.utc(2026, 12, 15, 22), precision: "instant", note: nil },
    { label: "injected: minutes on a July date", close_on: "2026-07-15", dates: "by 11:59 p.m. Eastern Time on July 15, 2026.",
      closes_at: Time.utc(2026, 7, 16, 3, 59), precision: "instant", note: nil },
    { label: "injected: noon", close_on: "2026-12-15", dates: "by 12 p.m. Eastern Time on December 15, 2026.",
      closes_at: Time.utc(2026, 12, 15, 17), precision: "instant", note: nil },
    { label: "injected: 12 noon", close_on: "2026-12-15", dates: "by 12 noon Eastern Time on December 15, 2026.",
      closes_at: Time.utc(2026, 12, 16, 4, 59, 59), precision: "day", note: "time_not_read" },
    { label: "injected: a meeting's hours in the close date's sentence", close_on: "2026-12-15", dates: "A public meeting will be held from 9 a.m. to 4 p.m. Eastern Time on December 15, 2026.",
      closes_at: Time.utc(2026, 12, 16, 4, 59, 59), precision: "day", note: "time_not_read" },
    { label: "injected: 12 a.m., which names the start of the day", close_on: "2026-12-15", dates: "by 12 a.m. Eastern Time on December 15, 2026.",
      closes_at: Time.utc(2026, 12, 16, 4, 59, 59), precision: "day", note: "time_not_read" },
    { label: "injected: an abbreviation between the hour and the date", close_on: "2026-12-15", dates: "no later than 5 p.m. Eastern Time (i.e. close of business) on December 15, 2026.",
      closes_at: Time.utc(2026, 12, 15, 22), precision: "instant", note: nil },
    { label: "injected: a time in a sentence that names another date", close_on: "2026-12-15", dates: "A public meeting runs from 9 a.m. to 5 p.m. Eastern Time on January 5, 2027. Comments are due by December 15, 2026.",
      closes_at: Time.utc(2026, 12, 16, 4, 59, 59), precision: "day", note: "time_not_read" },
    { label: "injected: an abbreviation that ends a sentence early", close_on: "2026-12-15", dates: "no later than 5 p.m. Eastern Time at the U.S. Department of Health and Human Services on December 15, 2026.",
      closes_at: Time.utc(2026, 12, 16, 4, 59, 59), precision: "day", note: "time_not_read" },
    { label: "injected: P.M. in capitals", close_on: "2026-12-15", dates: "no later than 5 P.M. Eastern Time on December 15, 2026.",
      closes_at: Time.utc(2026, 12, 16, 4, 59, 59), precision: "day", note: "time_not_read" },
    { label: "injected: a line break inside the date", close_on: "2026-12-15", dates: "no later than 5 p.m. Eastern Standard Time on December\n15, 2026.",
      closes_at: Time.utc(2026, 12, 15, 22), precision: "instant", note: nil },
    { label: "injected: an hour past 12", close_on: "2026-12-15", dates: "by 13 p.m. Eastern Time on December 15, 2026.",
      closes_at: Time.utc(2026, 12, 16, 4, 59, 59), precision: "day", note: "time_not_read" },
    { label: "injected: minutes past 59", close_on: "2026-12-15", dates: "by 5:60 p.m. Eastern Time on December 15, 2026.",
      closes_at: Time.utc(2026, 12, 16, 4, 59, 59), precision: "day", note: "time_not_read" }
  ]

  rows.each do |row|
    it "reads #{row[:label]}" do
      expect(described_class.call(row[:close_on], row[:dates])).to have_attributes(closes_at: row[:closes_at], precision: row[:precision], note: row[:note])
    end
  end

  it "keeps the verbatim date and the sentence that names it as raw" do
    dates = "Comments are invited. Submit them no later than 5 p.m. Eastern Standard Time on December 15, 2026."

    expect(described_class.call("2026-12-15", dates).raw).to eq("2026-12-15\nSubmit them no later than 5 p.m. Eastern Standard Time on December 15, 2026.")
  end

  it "keeps a line break inside the sentence as printed" do
    dates = "Submit them no later than 5 p.m. Eastern Time on December\n15, 2026."

    expect(described_class.call("2026-12-15", dates).raw).to eq("2026-12-15\n#{dates}")
  end
end
