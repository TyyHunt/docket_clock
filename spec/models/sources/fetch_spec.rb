require "rails_helper"

RSpec.describe Sources::Fetch do
  let(:fetched_at) { Time.utc(2026, 11, 28, 23) }

  def record(body: '{"data":[]}', status: 200, headers: {}, at: fetched_at)
    described_class.record(
      source: "regulations_gov",
      mode: "window",
      request_key: "/v4/documents?filter%5BagencyId%5D=CMS&page%5Bsize%5D=250&page%5Bnumber%5D=1",
      fetched_at: at,
      response: Sources::Response.new(status: status, headers: headers, body: body)
    )
  end

  it "stores a new 200 as ok with its body and SHA-256" do
    fetch = record

    expect(fetch).to have_attributes(status: "ok", http_status: 200, body: '{"data":[]}', body_sha256: Digest::SHA256.hexdigest('{"data":[]}'))
  end

  it "records a repeated body as unchanged once the earlier one was applied" do
    record.update!(applied_at: fetched_at)

    expect(record(at: fetched_at + 1.hour)).to have_attributes(status: "unchanged", body: nil, body_sha256: nil)
  end

  it "stores a repeated body again while the earlier one is unapplied" do
    record

    expect(record(at: fetched_at + 1.hour)).to have_attributes(status: "ok", body: '{"data":[]}')
  end

  it "compares with the last applied body, not an older one" do
    record(body: '{"data":[1]}').update!(applied_at: fetched_at)
    record(body: '{"data":[2]}', at: fetched_at + 1.hour).update!(applied_at: fetched_at + 1.hour)

    expect(record(body: '{"data":[1]}', at: fetched_at + 2.hours)).to have_attributes(status: "ok")
  end

  it "records a 429 as rate_limited with the remaining allowance" do
    fetch = record(status: 429, body: "Too Many Requests", headers: { "x-ratelimit-remaining" => "0" })

    expect(fetch).to have_attributes(status: "rate_limited", http_status: 429, body: nil, rate_remaining: 0)
  end

  it "records any other status as failed" do
    expect(record(status: 503, body: "Service Unavailable")).to have_attributes(status: "failed", http_status: 503, body: nil)
  end
end
