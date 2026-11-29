module Sources
  class RegulationsGovParser
    def self.call(body)
      response = JSON.parse(body)
      raise Malformed, "missing meta" unless response.key?("meta")

      response.fetch("data").map { |document| claim(document) }
    rescue JSON::ParserError, KeyError, ArgumentError => error
      raise Malformed, error.message
    end

    def self.claim(document)
      attributes = document.fetch("attributes")
      closes_raw = attributes.fetch("commentEndDate")

      Dockets::ClaimData.new(
        source: "regulations_gov",
        source_id: document.fetch("id"),
        agency: attributes.fetch("agencyId"),
        rg_docket_id: attributes.fetch("docketId"),
        fr_document_number: attributes.fetch("frDocNum"),
        title: attributes.fetch("title"),
        document_type: attributes.fetch("documentType"),
        subtype: attributes["subtype"],
        starts_at: time(attributes.fetch("commentStartDate")),
        closes_at: time(closes_raw),
        closes_precision: ("instant" if closes_raw),
        closes_raw: closes_raw,
        closes_note: nil,
        withdrawn: attributes.fetch("withdrawn") == true,
        provider_modified_at: time(attributes.fetch("lastModifiedDate"))
      )
    end

    def self.time(value)
      Time.iso8601(value) if value
    end

    private_class_method :claim, :time
  end
end
