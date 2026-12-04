module Sources
  class Sync
    PARSERS = { "federal_register" => FederalRegisterParser, "regulations_gov" => RegulationsGovParser }.freeze
    MODES = { "federal_register" => %w[window backfill], "regulations_gov" => %w[window sweep] }.freeze

    def initialize(source, mode, transport:, targets: nil)
      raise ArgumentError, "Sources.sync makes no #{mode} read of #{source}" unless MODES.fetch(source).include?(mode)

      @source = source
      @mode = mode
      @transport = transport
      @targets = targets
      @fetches = []
    end

    def call
      missed = read
      Dockets.close_passed
      raise Unavailable, "#{@source} window had a failed or unapplied read" if unfinished? && !rate_limited?

      missed
    ensure
      log
    end

    private

    def read
      case @mode
      when "window" then windows
      when "sweep" then sweeps
      else backfill
      end
    end

    def windows
      today = Dockets::Clock.now.in_time_zone.to_date.iso8601
      seen = []
      complete = true
      Rails.application.config_for(:agencies).each do |agency, slug|
        complete = pages(seen) { |page| Requests.window(@source, agency.to_s, slug, today, page) } && complete
        return [] if rate_limited?
      end
      complete && @source == "regulations_gov" ? Dockets.window_done(seen) : []
    end

    def sweeps
      (@targets || Dockets.sweepable).each do |docket|
        seen = []
        complete = pages(seen) { |page| Requests.sweep(docket, page) }
        return [] if rate_limited?

        Dockets.sweep_done(docket, seen) if complete
      end
      []
    end

    def backfill
      numbers = (@targets || Dockets.missing_fr_numbers).grep(Requests::FR_NUMBER) - Fetch.skipped_numbers(Dockets::Clock.now)
      numbers.sort.each_slice(Requests::BACKFILL_BATCH) do |batch|
        fetch, = get(Requests.backfill(batch))
        return [] if rate_limited?
        next if batch.one? || %w[ok unchanged].include?(fetch&.status)

        batch.each do |number|
          get(Requests.backfill([ number ]))
          return [] if rate_limited?
        end
      end
      []
    end

    def pages(seen)
      (1..Requests::MAX_PAGES).each do |page|
        fetch, body, claims = get(yield(page))
        return false unless claims && (fetch.status == "unchanged" || fetch.applied_at)

        seen.concat(claims.map(&:source_id))
        return true unless Requests.full_page?(@source, body)
      end
      false
    end

    def get(request_key)
      attributes = { source: @source, mode: @mode, request_key: request_key, fetched_at: Dockets::Clock.now }
      response = @transport.get(@source, request_key)
      fetch = Fetch.record(**attributes, response: response)
      @fetches << fetch
      claims = parse(fetch, response.body) if %w[ok unchanged].include?(fetch.status)
      Dockets.apply(fetch, claims) if claims && fetch.status == "ok"
      [ fetch, response.body, claims ]
    rescue *Transport::Live::NETWORK_ERRORS => error
      @fetches << Fetch.record_error(**attributes, error: error)
      nil
    rescue ActiveRecord::StatementInvalid => error
      Rails.logger.error("sync #{@source} #{@mode} #{request_key}: #{error.class}: #{error.message}")
      nil
    end

    def parse(fetch, body)
      PARSERS.fetch(@source).call(body)
    rescue Malformed
      fetch.update!(status: "malformed") if fetch.status == "ok"
      nil
    end

    def rate_limited?
      @fetches.last&.status == "rate_limited"
    end

    def unfinished?
      @mode == "window" && @fetches.any? { |fetch| fetch.status == "failed" || (fetch.status == "ok" && fetch.applied_at.nil?) }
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
