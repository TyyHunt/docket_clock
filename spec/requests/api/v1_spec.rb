require "rails_helper"

RSpec.describe "API v1", type: :request do
  fixtures :users

  let(:issued) { ApiToken.issue(user: users(:demo), name: "Consumer") }
  let(:token) { issued.first }
  let(:headers) { { "Authorization" => "Bearer #{issued.last}" } }

  before do
    Api::V1::BaseController::RATE_LIMIT_STORE.clear
    travel_to(Time.utc(2026, 11, 28, 23))
  end

  def json
    JSON.parse(response.body)
  end

  def problem(status, title)
    expect(response).to have_http_status(status)
    expect(response.media_type).to eq("application/problem+json")
    expect(json).to include("type" => "about:blank", "title" => title, "status" => status)
  end

  describe "authentication" do
    it "answers 401 with a Bearer challenge without a token" do
      get "/api/v1/events"

      problem(401, "Unauthorized")
      expect(response.headers["WWW-Authenticate"]).to eq('Bearer realm="api"')
    end

    it "answers 401 for a revoked token" do
      token.update!(revoked_at: Time.current)

      get "/api/v1/events", headers: headers

      problem(401, "Unauthorized")
    end

    it "records when a token was last used" do
      get "/api/v1/events", headers: headers

      expect(token.reload.last_used_at).to eq(Time.utc(2026, 11, 28, 23))
    end
  end

  describe "GET /api/v1/events" do
    before do
      read(regulations_gov("CMS-2026-3533-0002", "CMS-2026-3533", Time.utc(2026, 12, 16, 4, 59, 59)))
      read(regulations_gov("CMS-2026-3700-0001", "CMS-2026-3700", Time.utc(2026, 12, 20, 4, 59, 59)))
      travel_to(Time.utc(2026, 11, 28, 23, 30))
      read(regulations_gov("CMS-2026-3533-0002", "CMS-2026-3533", Time.utc(2026, 12, 23, 4, 59, 59)))
    end

    let(:ids) { Dockets::Event.order(:id).ids }

    it "returns events after a cursor in id order, the next cursor and the head, and stores the cursor as acknowledged" do
      get "/api/v1/events", params: { after: ids[0], limit: 1 }, headers: headers

      expect(response).to have_http_status(:ok)
      expect(json).to eq(
        "events" => [ {
          "id" => ids[1], "kind" => "docket.opened", "occurred_at" => "2026-11-28T23:00:00Z",
          "docket" => { "key" => "CMS-2026-3700", "agency" => "CMS", "title" => "Medicare Program; Proposed Rule", "status" => "single_source", "rule" => "D4", "plan_closes_at" => "2026-12-20T04:59:59Z", "plan_precision" => "instant", "retired_into" => nil },
          "previous" => { "status" => nil, "plan_closes_at" => nil }
        } ],
        "next_after" => ids[1],
        "head" => ids[2]
      )
      expect(token.reload.last_event_id).to eq(ids[0])
    end

    it "reads from the start with a default limit of 100, and keeps the cursor when nothing is newer" do
      get "/api/v1/events", headers: headers
      expect(json["events"].map { |event| event["id"] }).to eq(ids)

      get "/api/v1/events", params: { after: ids[2] }, headers: headers
      expect(json).to eq("events" => [], "next_after" => ids[2], "head" => ids[2])
    end

    [ { after: -1 }, { after: "abc" }, { after: "9223372036854775808" }, { limit: 0 }, { limit: 501 }, { limit: "1.5" } ].each do |params|
      it "answers 422 for #{params}" do
        get "/api/v1/events", params: params, headers: headers

        problem(422, "Unprocessable Content")
        expect(json["detail"]).to match(/#{params.keys.first}/)
      end
    end

    it "answers 422 for an after past the head, and keeps the acknowledged cursor" do
      get "/api/v1/events", params: { after: ids[2] + 1 }, headers: headers

      problem(422, "Unprocessable Content")
      expect(json["detail"]).to eq("after must be an integer in 0..#{ids[2]}")
      expect(token.reload.last_event_id).to be_nil
    end

    it "sends events that match docs/events/docket.v1.json" do
      schema = JSON.parse(Rails.root.join("docs/events/docket.v1.json").read)
      docket = schema.dig("properties", "docket")

      get "/api/v1/events", headers: headers

      expect(json["events"].size).to eq(3)
      json["events"].each do |event|
        expect(event.keys).to include(*schema["required"])
        expect(schema.dig("properties", "kind", "enum")).to include(event["kind"])
        expect(docket["properties"].keys).to include(*event["docket"].keys)
        expect(event["docket"].keys).to include(*docket["required"])
        %w[agency status plan_precision].each { |key| expect(docket.dig("properties", key, "enum")).to include(event["docket"][key]) }
        expect(event["docket"]["rule"]).to match(docket.dig("properties", "rule", "pattern"))
        expect(event["previous"].keys).to match_array(schema.dig("properties", "previous", "required"))
      end
    end

    it "stops at the head it reports, even when a newer event commits during the read" do
      allow(Dockets::Event).to receive(:maximum).with(:id).and_return(ids[1])

      get "/api/v1/events", headers: headers

      expect(json["events"].map { |event| event["id"] }).to eq(ids[0..1])
      expect(json).to include("next_after" => ids[1], "head" => ids[1])
    end

    it "treats a blank after or limit as absent" do
      get "/api/v1/events", params: { after: "", limit: "" }, headers: headers

      expect(json["events"].map { |event| event["id"] }).to eq(ids)
    end
  end

  describe "dockets" do
    before do
      read(
        regulations_gov("CMS-2026-3533-0002", "CMS-2026-3533", Time.utc(2026, 12, 16, 4, 59, 59), fr_document_number: "2026-21420"),
        regulations_gov("FDA-2026-D-11783-0002", "FDA-2026-D-11783", Time.utc(2026, 12, 29, 4, 59, 59), agency: "FDA"),
        regulations_gov("CMS-2026-3700-0001", "CMS-2026-3700", Time.utc(2026, 12, 20, 4, 59, 59))
      )
      read(federal_register("2026-21420", Time.utc(2026, 12, 15, 22), closes_raw: "2026-12-15\nno later than 5 p.m. Eastern Standard Time on December 15, 2026."))
    end

    def docket(key)
      Dockets::Docket.find_by!(key: key)
    end

    it "lists dockets by id after a cursor, filtered by agency and status" do
      get "/api/v1/dockets", params: { agency: "CMS", limit: 1 }, headers: headers

      expect(json).to eq(
        "dockets" => [ {
          "id" => docket("CMS-2026-3533").id, "key" => "CMS-2026-3533", "agency" => "CMS", "title" => "Medicare Program; Proposed Rule",
          "status" => "hour_differs", "rule" => "D6", "plan_closes_at" => "2026-12-15T22:00:00Z", "plan_precision" => "instant"
        } ],
        "next_after" => docket("CMS-2026-3533").id
      )

      get "/api/v1/dockets", params: { agency: "CMS", after: docket("CMS-2026-3533").id }, headers: headers
      expect(json["dockets"].map { |item| item["key"] }).to eq([ "CMS-2026-3700" ])

      get "/api/v1/dockets", params: { status: "single_source" }, headers: headers
      expect(json["dockets"].map { |item| item["key"] }).to eq([ "CMS-2026-3700", "FDA-2026-D-11783" ])
    end

    [ { status: "pending" }, { agency: "EPA" }, { limit: 201 } ].each do |params|
      it "answers 422 for #{params}" do
        get "/api/v1/dockets", params: params, headers: headers

        problem(422, "Unprocessable Content")
        expect(json["detail"]).to match(/#{params.keys.first}/)
      end
    end

    it "treats blank filters and paging as absent" do
      get "/api/v1/dockets", params: { agency: "", status: "", after: "", limit: "" }, headers: headers

      expect(json["dockets"].map { |item| item["key"] }).to eq([ "CMS-2026-3533", "CMS-2026-3700", "FDA-2026-D-11783" ])
    end

    it "shows a docket with every link's raw value, precision, method, set-aside reason and fetch" do
      get "/api/v1/dockets/#{docket("CMS-2026-3533").id}", headers: headers

      expect(json["links"]).to eq([
        { "source" => "federal_register", "source_id" => "2026-21420", "closes_at" => "2026-12-15T22:00:00Z", "closes_precision" => "instant",
          "closes_raw" => "2026-12-15\nno later than 5 p.m. Eastern Standard Time on December 15, 2026.", "closes_note" => nil,
          "link_method" => "fr_doc_num", "set_aside_reason" => nil, "fetch_id" => Dockets::Claim.find_by!(source_id: "2026-21420").fetch_id },
        { "source" => "regulations_gov", "source_id" => "CMS-2026-3533-0002", "closes_at" => "2026-12-16T04:59:59Z", "closes_precision" => "instant",
          "closes_raw" => "2026-12-16T04:59:59Z", "closes_note" => nil,
          "link_method" => "rg_docket", "set_aside_reason" => nil, "fetch_id" => Dockets::Claim.find_by!(source_id: "CMS-2026-3533-0002").fetch_id }
      ])
      expect(json).to include("key" => "CMS-2026-3533", "status" => "hour_differs")
    end

    it "answers 404 for a docket that does not exist" do
      get "/api/v1/dockets/0", headers: headers

      problem(404, "Not Found")
    end
  end

  it "answers 404 for a path under /api/v1 that does not exist" do
    get "/api/v1/nothing/here", headers: headers

    problem(404, "Not Found")
  end

  it "answers the 121st call within a minute with 429 and Retry-After: 60" do
    120.times { get "/api/v1/events", headers: headers }
    expect(response).to have_http_status(:ok)

    get "/api/v1/events", headers: headers

    problem(429, "Too Many Requests")
    expect(response.headers["Retry-After"]).to eq("60")
  end

  it "counts the 120 a minute per token across every endpoint" do
    other = { "Authorization" => "Bearer #{ApiToken.issue(user: users(:demo), name: "Spreadsheet").last}" }
    120.times { get "/api/v1/events", headers: headers }

    get "/api/v1/dockets", headers: headers
    problem(429, "Too Many Requests")

    get "/api/v1/dockets", headers: other
    expect(response).to have_http_status(:ok)
  end
end
