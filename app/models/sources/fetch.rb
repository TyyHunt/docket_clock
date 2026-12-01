module Sources
  class Fetch < ApplicationRecord
    STATUSES = %w[ok unchanged failed rate_limited malformed regressed].freeze
    SKIP_AFTER = %w[failed failed failed].freeze

    def self.record(source:, mode:, request_key:, fetched_at:, response:)
      create!(
        source: source,
        mode: mode,
        request_key: request_key,
        fetched_at: fetched_at,
        http_status: response.status,
        rate_remaining: response.headers["x-ratelimit-remaining"],
        **outcome(source, request_key, response)
      )
    end

    def self.skipped_numbers(now)
      backfills = where(source: "federal_register", mode: "backfill")
      keys = backfills.where(status: "failed", fetched_at: (now - 24.hours)..now).distinct.pluck(:request_key)
      keys = keys.select { |key| backfills.where(request_key: key).order(fetched_at: :desc, id: :desc).limit(3).pluck(:status) == SKIP_AFTER }
      keys.filter_map { |key| Requests.backfill_numbers(key) }.select(&:one?).flatten.sort
    end

    def self.record_error(error:, **attributes)
      create!(**attributes, status: "failed", error: "#{error.class}: #{error.message}")
    end

    def self.outcome(source, request_key, response)
      return { status: "rate_limited" } if response.status == 429
      return { status: "failed" } unless response.status == 200

      sha256 = Digest::SHA256.hexdigest(response.body)
      return { status: "unchanged" } if last_applied_sha256(source, request_key) == sha256

      { status: "ok", body: response.body, body_sha256: sha256 }
    end

    def self.last_applied_sha256(source, request_key)
      where(source: source, request_key: request_key).where.not(applied_at: nil).where.not(body_sha256: nil).order(fetched_at: :desc).pick(:body_sha256)
    end

    private_class_method :outcome, :last_applied_sha256
  end
end
