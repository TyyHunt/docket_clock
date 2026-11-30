module Claims
  def read(*claims)
    fetch = Sources::Fetch.create!(source: claims.first.source, mode: "window", request_key: "/#{SecureRandom.hex(4)}", status: "ok", body: "{}", body_sha256: Digest::SHA256.hexdigest("{}"), fetched_at: Time.current)
    Dockets.apply(fetch, claims)
    fetch
  end

  def regulations_gov(id, docket, closes_at, **changes)
    Dockets::ClaimData.new(
      source: "regulations_gov", source_id: id, agency: "CMS", rg_docket_id: docket, fr_document_number: nil,
      title: "Medicare Program; Proposed Rule", document_type: "Proposed Rule", subtype: nil, starts_at: nil,
      closes_at: closes_at, closes_precision: "instant", closes_raw: closes_at.iso8601, closes_note: nil, withdrawn: false, provider_modified_at: nil
    ).with(**changes)
  end

  def federal_register(number, closes_at, precision: "instant", **changes)
    Dockets::ClaimData.new(
      source: "federal_register", source_id: number, agency: "CMS", rg_docket_id: nil, fr_document_number: number,
      title: "Medicare Program; Proposed Rule", document_type: "Proposed Rule", subtype: nil, starts_at: nil,
      closes_at: closes_at, closes_precision: precision, closes_raw: closes_at.in_time_zone("America/New_York").to_date.iso8601, closes_note: nil, withdrawn: false, provider_modified_at: nil
    ).with(**changes)
  end
end
