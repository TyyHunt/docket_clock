module Sources
  class Sync
    PARSERS = { "federal_register" => FederalRegisterParser, "regulations_gov" => RegulationsGovParser }.freeze

    def initialize(source, mode, transport:)
      raise ArgumentError, "Sources.sync makes no #{mode} read yet" unless mode == "window"

      @source = source
      @mode = mode
      @transport = transport
      @fetches = []
    end

    def call
      today = Dockets::Clock.now.in_time_zone.to_date.iso8601
      outcomes = []
      Rails.application.config_for(:agencies).each do |agency, slug|
        outcomes << window(agency.to_s, slug, today)
        return if outcomes.last == "rate_limited"
      end
      raise Unavailable, "#{@source} window had a failed request" if outcomes.include?("failed")
    ensure
      log
    end

    private

    def window(agency, slug, today)
      (1..Requests::MAX_PAGES).each do |page|
        request_key = Requests.window(@source, agency, slug, today, page)
        attributes = { source: @source, mode: @mode, request_key: request_key, fetched_at: Dockets::Clock.now }
        response = @transport.get(@source, request_key)
        fetch = Fetch.record(**attributes, response: response)
        @fetches << fetch
        apply(fetch) if fetch.status == "ok"
        return fetch.status unless %w[ok unchanged].include?(fetch.status) && Requests.full_page?(@source, response.body)
      rescue *Transport::Live::NETWORK_ERRORS => error
        @fetches << Fetch.record_error(**attributes, error: error)
        return "failed"
      end
      "ok"
    end

    def apply(fetch)
      Dockets.apply(fetch, PARSERS.fetch(@source).call(fetch.body))
    rescue Malformed
      fetch.update!(status: "malformed")
    end

    def log
      statuses = @fetches.map(&:status)
      Rails.logger.info(
        "sync #{@source} #{@mode}: requests=#{@fetches.size} ok=#{statuses.count("ok")} unchanged=#{statuses.count("unchanged")} " \
        "failed=#{statuses.count("failed")} applied=#{@fetches.sum(&:records_applied)} refused=#{@fetches.sum(&:records_refused)}"
      )
    end
  end
end
