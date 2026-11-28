module Sources
  class Recorder
    CATCH_ALL = /_FRDOC_\d{4}\z/
    MAX_PAGES = 20
    FEDERAL_REGISTER_FIELDS = %w[document_number title type agencies publication_date comments_close_on dates html_url].freeze

    def initialize(dir:, agencies:, transport:, clock:)
      @dir = Pathname(dir)
      @agencies = agencies
      @transport = transport
      @clock = clock
    end

    def call
      today = @clock.call.in_time_zone.to_date.iso8601
      published = @agencies.flat_map { |code, slug| federal_register_window(code, slug, today) }
      documents = @agencies.keys.flat_map { |code| regulations_gov_window(code, today) }
      documents += dockets(documents).flat_map { |docket| regulations_gov_sweep(docket) }
      missing = documents.filter_map { |document| document.dig("attributes", "frDocNum") }.grep(/\A[A-Za-z0-9-]+\z/).uniq - published

      missing.each_slice(20).with_index(1) do |numbers, batch|
        get("federal_register", "backfill", "backfill-#{batch}", query("/api/v1/documents/#{numbers.join(",")}.json", "fields[]" => FEDERAL_REGISTER_FIELDS))
      end
    end

    private

    def federal_register_window(code, slug, today)
      documents = pages("federal_register", "window", "window-#{code}", "results", 100) do |page|
        query("/api/v1/documents.json", "conditions[agencies][]" => slug, "conditions[comment_date][gte]" => today, "per_page" => 100, "page" => page, "fields[]" => FEDERAL_REGISTER_FIELDS)
      end
      documents.map { |document| document["document_number"] }
    end

    def regulations_gov_window(code, today)
      pages("regulations_gov", "window", "window-#{code}", "data", 250) do |page|
        query("/v4/documents", "filter[agencyId]" => code, "filter[commentEndDate][ge]" => today, "page[size]" => 250, "page[number]" => page)
      end
    end

    def regulations_gov_sweep(docket)
      pages("regulations_gov", "sweep", "sweep-#{docket}", "data", 250) do |page|
        query("/v4/documents", "filter[docketId]" => docket, "page[size]" => 250, "page[number]" => page)
      end
    end

    def dockets(documents)
      documents.filter_map { |document| document.dig("attributes", "docketId") }.uniq.grep_v(CATCH_ALL)
    end

    def pages(source, mode, name, list, size)
      items = []
      (1..MAX_PAGES).each do |page|
        response = get(source, mode, "#{name}-#{page}", yield(page))
        break unless response.status == 200

        batch = JSON.parse(response.body).fetch(list, [])
        items.concat(batch)
        break if batch.size < size
      end
      items
    end

    def query(path, params)
      "#{path}?#{URI.encode_www_form(params)}"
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
