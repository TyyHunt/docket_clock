module Sources
  class Sync
    PARSERS = { "federal_register" => FederalRegisterParser, "regulations_gov" => RegulationsGovParser }.freeze

    def initialize(source, transport:)
      @source = source
      @transport = transport
    end

    def call
      today = Dockets::Clock.now.in_time_zone.to_date.iso8601
      outcomes = []
      Rails.application.config_for(:agencies).each do |agency, slug|
        outcomes << window(agency.to_s, slug, today)
        return if outcomes.last == "rate_limited"
      end
      raise Unavailable, "#{@source} window had a failed request" if outcomes.include?("failed")
    end

    private

    def window(agency, slug, today)
      (1..Requests::MAX_PAGES).each do |page|
        request_key = Requests.window(@source, agency, slug, today, page)
        response = @transport.get(@source, request_key)
        fetch = Fetch.record(source: @source, mode: "window", request_key: request_key, fetched_at: Dockets::Clock.now, response: response)
        apply(fetch) if fetch.status == "ok"
        return fetch.status unless %w[ok unchanged].include?(fetch.status) && Requests.full_page?(@source, response.body)
      end
      "ok"
    end

    def apply(fetch)
      Dockets.apply(fetch, PARSERS.fetch(@source).call(fetch.body))
    rescue Malformed
      fetch.update!(status: "malformed")
    end
  end
end
