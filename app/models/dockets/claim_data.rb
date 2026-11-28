module Dockets
  ClaimData = Data.define(
    :source, :source_id, :agency, :rg_docket_id, :fr_document_number, :title, :document_type, :subtype,
    :starts_at, :closes_at, :closes_precision, :closes_raw, :closes_note, :withdrawn, :provider_modified_at
  )
end
