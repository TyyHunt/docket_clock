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

    it "refuses a status change other than ok to malformed or regressed" do
      fetch = insert

      expect { fetch.update_columns(status: "failed") }.to raise_error(ActiveRecord::StatementInvalid, /status can only move/)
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
end
