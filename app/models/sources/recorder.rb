module Sources
  class Recorder
    def initialize(dir:, agencies:, transport:, clock:)
      @dir = Pathname(dir)
      @agencies = agencies
      @transport = transport
      @clock = clock
    end

    def call
      record
    rescue StandardError, SignalException
      @dir.rmtree if @dir.exist?
      raise
    end

    private

    def record
      today = @clock.call.in_time_zone.to_date.iso8601
      published = @agencies.flat_map { |code, slug| window("federal_register", code, slug, today, "results") }.map { |document| document["document_number"] }
      documents = @agencies.flat_map { |code, slug| window("regulations_gov", code, slug, today, "data") }
      documents += dockets(documents).flat_map { |docket| pages("regulations_gov", "sweep", "sweep-#{docket}", "data") { |page| Requests.sweep(docket, page) } }
      missing = documents.filter_map { |document| document.dig("attributes", "frDocNum") }.grep(Requests::FR_NUMBER).uniq - published

      missing.sort.each_slice(Requests::BACKFILL_BATCH).with_index(1) do |numbers, batch|
        get("federal_register", "backfill", "backfill-#{batch}", Requests.backfill(numbers))
      end
    end

    def window(source, code, slug, today, list)
      pages(source, "window", "window-#{code}", list) { |page| Requests.window(source, code, slug, today, page) }
    end

    def dockets(documents)
      documents.filter_map { |document| document.dig("attributes", "docketId") }.uniq.grep(/\A[\w-]+\z/).grep_v(Dockets::CATCH_ALL)
    end

    def pages(source, mode, name, list)
      items = []
      (1..Requests::MAX_PAGES).each do |page|
        response = get(source, mode, "#{name}-#{page}", yield(page))
        break unless response.status == 200

        items.concat(JSON.parse(response.body).fetch(list, []).grep(Hash))
        break unless Requests.full_page?(source, response.body)
      rescue *PARSE_ERRORS
        break
      end
      items
    end

    def get(source, mode, name, request_key)
      response = @transport.get(source, request_key)
      write(source, name, response.body, source: source, mode: mode, request_key: request_key, http_status: response.status, headers: response.headers, fetched_at: @clock.call.utc.iso8601)
      response
    end

    def write(source, name, body, sidecar)
      folder = @dir.join(source)
      folder.mkpath
      folder.join("#{name}.json").binwrite(body)
      folder.join("#{name}.meta.json").write(JSON.pretty_generate(sidecar) + "\n")
    end
  end
end
