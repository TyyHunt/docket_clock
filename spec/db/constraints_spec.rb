require "rails_helper"

RSpec.describe "Database constraints" do
  describe "fetches" do
    let(:fetched_at) { Time.utc(2026, 11, 28, 23) }

    def insert(**attributes)
      Sources::Fetch.create!({
        source: "regulations_gov",
        mode: "window",
        request_key: "/v4/documents",
        status: "ok",
        body: "{}",
        body_sha256: Digest::SHA256.hexdigest("{}"),
        fetched_at: fetched_at
      }.merge(attributes))
    end

    it "refuses an unknown source" do
      expect { insert(source: "openfda") }.to raise_error(ActiveRecord::CheckViolation, /fetches_source/)
    end

    it "refuses an unknown mode" do
      expect { insert(mode: "hourly") }.to raise_error(ActiveRecord::CheckViolation, /fetches_mode/)
    end

    it "refuses an unknown status" do
      expect { insert(status: "skipped", body: nil, body_sha256: nil) }.to raise_error(ActiveRecord::CheckViolation, /fetches_status/)
    end

    it "refuses a SHA-256 that does not match the body" do
      expect { insert(body_sha256: "0" * 64) }.to raise_error(ActiveRecord::CheckViolation, /fetches_body_sha256/)
    end

    it "refuses an ok fetch without a body" do
      expect { insert(body: nil, body_sha256: nil) }.to raise_error(ActiveRecord::CheckViolation, /fetches_body_by_status/)
    end

    it "refuses a failed fetch with a body" do
      expect { insert(status: "failed") }.to raise_error(ActiveRecord::CheckViolation, /fetches_body_by_status/)
    end

    it "refuses a replayed_from that does not exist" do
      expect { insert(replayed_from_id: 0) }.to raise_error(ActiveRecord::InvalidForeignKey)
    end

    it "refuses DELETE" do
      fetch = insert

      expect { fetch.delete }.to raise_error(ActiveRecord::StatementInvalid, /never deleted/)
    end

    it "refuses an UPDATE of the body" do
      fetch = insert

      expect { fetch.update_columns(body: "[]", body_sha256: Digest::SHA256.hexdigest("[]")) }.to raise_error(ActiveRecord::StatementInvalid, /keeps its body/)
    end

    it "refuses an UPDATE of the request key" do
      fetch = insert

      expect { fetch.update_columns(request_key: "/v4/dockets") }.to raise_error(ActiveRecord::StatementInvalid, /keeps its body/)
    end

    { source: "federal_register", mode: "sweep", fetched_at: Time.utc(2026, 11, 29), body_sha256: "0" * 64 }.each do |column, value|
      it "refuses an UPDATE of #{column} alone" do
        fetch = insert

        expect { fetch.update_columns(column => value) }.to raise_error(ActiveRecord::StatementInvalid, /keeps its body/)
      end
    end

    it "refuses a status change other than ok to malformed or regressed" do
      fetch = insert

      expect { fetch.update_columns(status: "failed") }.to raise_error(ActiveRecord::StatementInvalid, /status can only move/)
    end

    it "refuses malformed to become regressed" do
      fetch = insert
      fetch.update_columns(status: "malformed")

      expect { fetch.update_columns(status: "regressed") }.to raise_error(ActiveRecord::StatementInvalid, /status can only move/)
    end

    it "refuses applied_at on a fetch that is not ok" do
      expect { insert(status: "failed", body: nil, body_sha256: nil, applied_at: fetched_at) }.to raise_error(ActiveRecord::CheckViolation, /fetches_applied_when_ok/)
    end

    it "refuses an applied fetch becoming malformed" do
      fetch = insert(applied_at: fetched_at)

      expect { fetch.update_columns(status: "malformed") }.to raise_error(ActiveRecord::CheckViolation, /fetches_applied_when_ok/)
    end

    it "allows ok to become malformed or regressed" do
      expect { insert.update_columns(status: "malformed") }.not_to raise_error
      expect { insert.update_columns(status: "regressed") }.not_to raise_error
    end

    it "refuses a second applied_at" do
      fetch = insert
      fetch.update_columns(applied_at: fetched_at)

      expect { fetch.update_columns(applied_at: fetched_at + 1.hour) }.to raise_error(ActiveRecord::StatementInvalid, /applied_at is set once/)
    end
  end

  describe "claims" do
    let(:fetch) { Sources::Fetch.create!(source: "regulations_gov", mode: "window", request_key: "/v4/documents", status: "ok", body: "{}", body_sha256: Digest::SHA256.hexdigest("{}"), fetched_at: Time.utc(2026, 11, 28, 23)) }

    def insert(**attributes)
      Dockets::Claim.create!({
        source: "regulations_gov",
        source_id: "CMS-2026-3533-0002",
        agency: "CMS",
        closes_at: Time.utc(2026, 12, 16, 4, 59, 59),
        closes_precision: "day",
        provider_modified_at: fetch.fetched_at,
        fetched_at: fetch.fetched_at,
        fetch_id: fetch.id
      }.merge(attributes))
    end

    it "refuses an unknown source" do
      expect { insert(source: "openfda") }.to raise_error(ActiveRecord::CheckViolation, /claims_source/)
    end

    it "refuses a second claim for the same source and id" do
      insert

      expect { insert }.to raise_error(ActiveRecord::RecordNotUnique)
    end

    it "refuses an unknown closing precision" do
      expect { insert(closes_precision: "hour") }.to raise_error(ActiveRecord::CheckViolation, /claims_closes_precision/)
    end

    it "refuses a closing time without a precision" do
      expect { insert(closes_precision: nil) }.to raise_error(ActiveRecord::CheckViolation, /claims_closes_at_with_precision/)
    end

    it "refuses a precision without a closing time" do
      expect { insert(closes_at: nil) }.to raise_error(ActiveRecord::CheckViolation, /claims_closes_at_with_precision/)
    end

    it "refuses a day-precision close that is not 11:59:59 p.m. Eastern" do
      expect { insert(closes_at: Time.utc(2026, 12, 16, 0)) }.to raise_error(ActiveRecord::CheckViolation, /claims_day_closes_at_end_of_day/)
    end

    it "refuses a day-precision close a microsecond before midnight Eastern" do
      expect { insert(closes_at: Time.utc(2026, 12, 16, 4, 59, Rational(59_999_999, 1_000_000))) }.to raise_error(ActiveRecord::CheckViolation, /claims_day_closes_at_end_of_day/)
    end

    it "accepts a day-precision close at 11:59:59 p.m. Eastern Daylight Time" do
      expect { insert(closes_at: Time.utc(2026, 7, 16, 3, 59, 59)) }.not_to raise_error
    end

    it "refuses a modify time later than the fetch time" do
      expect { insert(provider_modified_at: fetch.fetched_at + 1.second) }.to raise_error(ActiveRecord::CheckViolation, /claims_modified_by_fetch/)
    end

    it "refuses an unknown closing note" do
      expect { insert(closes_note: "guessed") }.to raise_error(ActiveRecord::CheckViolation, /claims_closes_note/)
    end

    it "refuses a fetch that does not exist" do
      expect { insert(fetch_id: 0) }.to raise_error(ActiveRecord::InvalidForeignKey)
    end
  end

  describe "dockets, docket_claims, events and settings" do
    let(:fetch) { Sources::Fetch.create!(source: "regulations_gov", mode: "window", request_key: "/v4/documents", status: "ok", body: "{}", body_sha256: Digest::SHA256.hexdigest("{}"), fetched_at: Time.utc(2026, 11, 28, 23)) }
    let(:claim) { Dockets::Claim.create!(source: "regulations_gov", source_id: "CMS-2026-3533-0002", agency: "CMS", provider_modified_at: fetch.fetched_at, fetched_at: fetch.fetched_at, fetch_id: fetch.id) }

    def docket(**attributes)
      Dockets::Docket.create!({ key: "CMS-2026-3533", status: "hour_differs", rule: "D6" }.merge(attributes))
    end

    def link(**attributes)
      Dockets::DocketClaim.new({ docket_id: docket.id, claim_id: claim.id, link_method: "rg_docket" }.merge(attributes)).tap { |link| link.save!(validate: false) }
    end

    def event(**attributes)
      Dockets::Event.create!({ docket_id: docket.id, kind: "docket.opened", payload: {}, occurred_at: Time.utc(2026, 11, 28, 23) }.merge(attributes))
    end

    it "refuses a second docket with the same key" do
      docket

      expect { docket }.to raise_error(ActiveRecord::RecordNotUnique)
    end

    it "refuses an unknown docket status" do
      expect { docket(status: "pending") }.to raise_error(ActiveRecord::CheckViolation, /dockets_status/)
    end

    it "refuses a rule DeadlinePolicy does not have" do
      expect { docket(rule: "D8") }.to raise_error(ActiveRecord::CheckViolation, /dockets_rule/)
    end

    it "refuses a plan without a precision" do
      expect { docket(plan_claim_id: claim.id, plan_closes_at: Time.utc(2026, 12, 15, 22)) }.to raise_error(ActiveRecord::CheckViolation, /dockets_plan_with_precision/)
    end

    it "refuses a precision without a plan" do
      expect { docket(plan_precision: "instant") }.to raise_error(ActiveRecord::CheckViolation, /dockets_plan_with_precision/)
    end

    it "refuses an unknown plan precision" do
      expect { docket(plan_claim_id: claim.id, plan_closes_at: Time.utc(2026, 12, 15, 22), plan_precision: "hour") }.to raise_error(ActiveRecord::CheckViolation, /dockets_plan_precision/)
    end

    it "refuses a plan claim without a planned instant" do
      expect { docket(plan_claim_id: claim.id) }.to raise_error(ActiveRecord::CheckViolation, /dockets_plan_claim_with_instant/)
    end

    it "refuses a planned instant without a plan claim" do
      expect { docket(plan_closes_at: Time.utc(2026, 12, 15, 22), plan_precision: "instant") }.to raise_error(ActiveRecord::CheckViolation, /dockets_plan_claim_with_instant/)
    end

    it "refuses a retired docket that names no successor" do
      expect { docket(status: "retired") }.to raise_error(ActiveRecord::CheckViolation, /dockets_retired_into/)
    end

    it "refuses a successor on a docket that is not retired" do
      successor = docket(key: "CMS-2026-3763")

      expect { docket(retired_into_id: successor.id) }.to raise_error(ActiveRecord::CheckViolation, /dockets_retired_into/)
    end

    it "refuses a plan claim that does not exist" do
      expect { docket(plan_claim_id: 0, plan_closes_at: Time.utc(2026, 12, 15, 22), plan_precision: "instant") }.to raise_error(ActiveRecord::InvalidForeignKey)
    end

    it "refuses a successor docket that does not exist" do
      expect { docket(status: "retired", retired_into_id: 0) }.to raise_error(ActiveRecord::InvalidForeignKey)
    end

    it "refuses a second link between the same docket and claim" do
      first = link

      expect { Dockets::DocketClaim.create!(docket_id: first.docket_id, claim_id: claim.id, link_method: "fr_doc_num") }.to raise_error(ActiveRecord::RecordNotUnique)
    end

    it "refuses an unknown link method" do
      expect { link(link_method: "title") }.to raise_error(ActiveRecord::CheckViolation, /docket_claims_link_method/)
    end

    it "refuses an unknown set-aside reason" do
      expect { link(set_aside_reason: "looks_wrong") }.to raise_error(ActiveRecord::CheckViolation, /docket_claims_set_aside_reason/)
    end

    it "refuses a link to a docket that does not exist" do
      expect { link(docket_id: 0) }.to raise_error(ActiveRecord::InvalidForeignKey)
    end

    it "refuses a link to a claim that does not exist" do
      expect { link(claim_id: 0) }.to raise_error(ActiveRecord::InvalidForeignKey)
    end

    it "refuses deleting a claim that a docket links" do
      link

      expect { claim.delete }.to raise_error(ActiveRecord::StatementInvalid, /RestrictViolation/)
    end

    it "refuses deleting a claim that a docket plans against" do
      docket(plan_claim_id: claim.id, plan_closes_at: Time.utc(2026, 12, 15, 22), plan_precision: "instant")

      expect { claim.delete }.to raise_error(ActiveRecord::StatementInvalid, /RestrictViolation/)
    end

    it "refuses deleting a docket that a link names" do
      written = link

      expect { Dockets::Docket.find(written.docket_id).delete }.to raise_error(ActiveRecord::StatementInvalid, /RestrictViolation/)
    end

    it "refuses deleting a docket that an event names" do
      written = event

      expect { Dockets::Docket.find(written.docket_id).delete }.to raise_error(ActiveRecord::StatementInvalid, /RestrictViolation/)
    end

    it "refuses deleting a docket another docket was retired into" do
      successor = docket(key: "CMS-2026-3763")
      docket(status: "retired", retired_into_id: successor.id)

      expect { successor.delete }.to raise_error(ActiveRecord::StatementInvalid, /RestrictViolation/)
    end

    it "refuses an unknown event kind" do
      expect { event(kind: "docket.renamed") }.to raise_error(ActiveRecord::CheckViolation, /events_kind/)
    end

    it "refuses an event for a docket that does not exist" do
      expect { event(docket_id: 0) }.to raise_error(ActiveRecord::InvalidForeignKey)
    end

    it "refuses an UPDATE of an event" do
      written = event

      expect { written.update_columns(kind: "docket.retired") }.to raise_error(ActiveRecord::StatementInvalid, /events are append-only/)
    end

    it "refuses DELETE of an event" do
      written = event

      expect { written.delete }.to raise_error(ActiveRecord::StatementInvalid, /events are append-only/)
    end

    it "draws event ids from a sequence that caches one value" do
      expect(ActiveRecord::Base.connection.select_value("SELECT cache_size FROM pg_sequences WHERE sequencename = 'events_id_seq'")).to eq(1)
    end

    it "refuses a second settings row" do
      Dockets::Setting.create!

      expect { Dockets::Setting.create! }.to raise_error(ActiveRecord::RecordNotUnique)
    end

    it "refuses a settings row with any id but 1" do
      expect { Dockets::Setting.create!(id: 2) }.to raise_error(ActiveRecord::CheckViolation, /settings_one_row/)
    end
  end

  describe "api_tokens" do
    fixtures :users

    def insert(**attributes)
      ApiToken.new({ user: users(:demo), name: "Consumer", token_digest: Digest::SHA256.hexdigest("secret") }.merge(attributes)).tap { |token| token.save!(validate: false) }
    end

    it "refuses a second token with the same digest" do
      insert

      expect { insert(name: "Another") }.to raise_error(ActiveRecord::RecordNotUnique)
    end

    it "refuses a digest that is not 64 lowercase hex characters" do
      expect { insert(token_digest: "secret") }.to raise_error(ActiveRecord::CheckViolation, /api_tokens_token_digest/)
    end

    it "refuses a blank name" do
      expect { insert(name: " ") }.to raise_error(ActiveRecord::CheckViolation, /api_tokens_name/)
    end

    it "refuses a name of tabs and line breaks" do
      expect { insert(name: "\t\n") }.to raise_error(ActiveRecord::CheckViolation, /api_tokens_name/)
    end

    it "refuses a negative acknowledged cursor" do
      expect { insert(last_event_id: -1) }.to raise_error(ActiveRecord::CheckViolation, /api_tokens_last_event_id/)
    end

    it "refuses a user that does not exist" do
      expect { insert(user_id: 0) }.to raise_error(ActiveRecord::InvalidForeignKey)
    end
  end

  describe "users and sessions" do
    fixtures :users

    it "refuses a second person with the same email address" do
      expect { User.new(email_address: "demo@example.com", password: "a long passphrase").save!(validate: false) }.to raise_error(ActiveRecord::RecordNotUnique)
    end

    it "refuses a session for a person who does not exist" do
      expect { Session.new(user_id: 0).save!(validate: false) }.to raise_error(ActiveRecord::InvalidForeignKey)
    end
  end

  it "keeps every time in the app's tables with its zone" do
    naive = ActiveRecord::Base.connection.select_values(<<~SQL)
      SELECT table_name || '.' || column_name FROM information_schema.columns
      WHERE table_schema = 'public' AND data_type = 'timestamp without time zone'
        AND table_name NOT LIKE 'solid\\_%' AND table_name <> 'ar_internal_metadata'
      ORDER BY 1
    SQL

    expect(naive).to be_empty
  end
end
