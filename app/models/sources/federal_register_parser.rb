module Sources
  class FederalRegisterParser
    def self.call(body)
      agencies = Rails.application.config_for(:agencies).to_h { |code, slug| [ slug, code.to_s ] }

      json = JSON.parse(body)
      results = json.is_a?(Hash) && json.key?("document_number") ? [ json ] : json.fetch("results")
      results.filter_map do |result|
        agency = result.fetch("agencies").filter_map { |named| agencies[named["slug"]] }.first
        claim(result, agency) if agency
      end
    rescue *PARSE_ERRORS => error
      raise Malformed, error.message
    end

    def self.claim(result, agency)
      number = result.fetch("document_number") || raise(KeyError, "document_number is null")
      close_on = result.fetch("comments_close_on")
      dates = result.fetch("dates")
      close = PrintedHour.call(close_on, dates) if close_on

      Dockets::ClaimData.new(
        source: "federal_register",
        source_id: number,
        agency: agency,
        rg_docket_id: nil,
        fr_document_number: number,
        title: result.fetch("title"),
        document_type: result.fetch("type"),
        subtype: nil,
        starts_at: nil,
        closes_at: close&.closes_at,
        closes_precision: close&.precision,
        closes_raw: close&.raw,
        closes_note: close&.note,
        withdrawn: false,
        provider_modified_at: nil
      )
    end

    private_class_method :claim
  end
end
