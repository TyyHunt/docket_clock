module Sources
  module Requests
    MAX_PAGES = 20
    BACKFILL_BATCH = 20
    FR_NUMBER = /\A[A-Za-z0-9-]+\z/
    FEDERAL_REGISTER_FIELDS = %w[document_number title type agencies publication_date comments_close_on dates html_url].freeze

    def self.window(source, agency, slug, today, page)
      if source == "federal_register"
        query("/api/v1/documents.json", "conditions[agencies][]" => slug, "conditions[comment_date][gte]" => today, "per_page" => 100, "page" => page, "fields[]" => FEDERAL_REGISTER_FIELDS)
      else
        query("/v4/documents", "filter[agencyId]" => agency, "filter[commentEndDate][ge]" => today, "page[size]" => 250, "page[number]" => page)
      end
    end

    def self.sweep(docket, page)
      query("/v4/documents", "filter[docketId]" => docket, "page[size]" => 250, "page[number]" => page)
    end

    def self.backfill(numbers)
      query("/api/v1/documents/#{numbers.join(",")}.json", "fields[]" => FEDERAL_REGISTER_FIELDS)
    end

    def self.sweep_docket(request_key)
      URI.decode_www_form(URI(request_key).query.to_s).to_h["filter[docketId]"]
    end

    def self.backfill_numbers(request_key)
      request_key[%r{\A/api/v1/documents/([^/?]+)\.json}, 1]&.split(",")
    end

    def self.full_page?(source, body)
      list, size = source == "federal_register" ? [ "results", 100 ] : [ "data", 250 ]
      JSON.parse(body).fetch(list, []).size == size
    end

    def self.query(path, params)
      "#{path}?#{URI.encode_www_form(params)}"
    end

    private_class_method :query
  end
end
