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
      Rails.application.config_for(:agencies).each do |agency, slug|
        window(agency.to_s, slug, today)
        return if @fetches.last.status == "rate_limited"
      end
      unfinished = @fetches.any? { |fetch| fetch.status == "failed" || (fetch.status == "ok" && fetch.applied_at.nil?) }
      raise Unavailable, "#{@source} window had a failed or unapplied read" if unfinished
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
        break unless %w[ok unchanged].include?(fetch.status) && Requests.full_page?(@source, response.body)
      rescue *Transport::Live::NETWORK_ERRORS => error
        @fetches << Fetch.record_error(**attributes, error: error)
        break
      rescue ActiveRecord::StatementInvalid
        break
      end
    end

    def apply(fetch)
      Dockets.apply(fetch, PARSERS.fetch(@source).call(fetch.body))
    rescue Malformed
      fetch.update!(status: "malformed")
    end

    def log
      statuses = @fetches.map(&:status)
      counts = %w[ok unchanged malformed regressed rate_limited failed].map { |status| "#{status}=#{statuses.count(status)}" }
      Rails.logger.info(
        "sync #{@source} #{@mode}: requests=#{@fetches.size} #{counts.join(" ")} " \
        "applied=#{@fetches.sum(&:records_applied)} refused=#{@fetches.sum(&:records_refused)}"
      )
    end
  end
end
