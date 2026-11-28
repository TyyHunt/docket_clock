module Dockets
  class Apply
    Result = Data.define(:applied, :unchanged, :refused)

    UPSERT = <<~SQL
      INSERT INTO claims (
        source, source_id, agency, rg_docket_id, fr_document_number, title, document_type, subtype,
        starts_at, closes_at, closes_precision, closes_raw, closes_note, withdrawn,
        provider_modified_at, fetched_at, fetch_id
      )
      SELECT
        source, source_id, agency, rg_docket_id, fr_document_number, title, document_type, subtype,
        starts_at, closes_at, closes_precision, closes_raw, closes_note, withdrawn,
        provider_modified_at, fetched_at, fetch_id
      FROM jsonb_populate_recordset(NULL::claims, $1::jsonb)
      ON CONFLICT (source, source_id) DO UPDATE SET
        agency = EXCLUDED.agency,
        rg_docket_id = EXCLUDED.rg_docket_id,
        fr_document_number = EXCLUDED.fr_document_number,
        title = EXCLUDED.title,
        document_type = EXCLUDED.document_type,
        subtype = EXCLUDED.subtype,
        starts_at = EXCLUDED.starts_at,
        closes_at = EXCLUDED.closes_at,
        closes_precision = EXCLUDED.closes_precision,
        closes_raw = EXCLUDED.closes_raw,
        closes_note = EXCLUDED.closes_note,
        withdrawn = EXCLUDED.withdrawn,
        provider_modified_at = EXCLUDED.provider_modified_at,
        fetched_at = EXCLUDED.fetched_at,
        fetch_id = EXCLUDED.fetch_id
      WHERE (claims.provider_modified_at, claims.fetched_at) < (EXCLUDED.provider_modified_at, EXCLUDED.fetched_at)
      RETURNING id, source, source_id
    SQL

    def initialize(fetch, claim_data)
      @fetch = fetch
      @claim_data = claim_data
    end

    def call
      rows = newest_per_claim(@claim_data.map { |data| row(data) })
      stored = stored_pairs(rows)
      matches = rows.select { |row| stored.key?(key(row)) }

      if matches.any? && matches.all? { |row| older?(row, stored) }
        @fetch.update!(status: "regressed")
        return Result.new(applied: [], unchanged: 0, refused: 0)
      end

      applied = upsert(rows)
      skipped = rows.reject { |row| applied.key?(key(row)) }
      Result.new(
        applied: applied.values,
        unchanged: skipped.count { |row| pair(row) == stored[key(row)] },
        refused: skipped.count { |row| older?(row, stored) }
      )
    end

    private

    def row(data)
      fetched_at = @fetch.fetched_at.utc.floor(6)
      modified_at = [ data.provider_modified_at || fetched_at, fetched_at ].min.utc.floor(6)
      data.to_h.merge(provider_modified_at: modified_at, fetched_at: fetched_at, fetch_id: @fetch.id)
    end

    def newest_per_claim(rows)
      rows.group_by { |row| key(row) }.map { |_key, copies| copies.max_by { |row| pair(row) } }
    end

    def stored_pairs(rows)
      Claim.where([ :source, :source_id ] => rows.map { |row| key(row) })
        .pluck(:source, :source_id, :provider_modified_at, :fetched_at)
        .to_h { |source, source_id, modified_at, fetched_at| [ [ source, source_id ], [ modified_at.utc, fetched_at.utc ] ] }
    end

    def upsert(rows)
      json = rows.map { |row| row.transform_values { |value| value.is_a?(Time) ? value.iso8601(6) : value } }.to_json
      Claim.with_connection { |connection| connection.exec_query(UPSERT, "Dockets::Apply", [ json ]) }
        .rows.to_h { |id, source, source_id| [ [ source, source_id ], id ] }
    end

    def key(row)
      [ row[:source], row[:source_id] ]
    end

    def pair(row)
      [ row[:provider_modified_at], row[:fetched_at] ]
    end

    def older?(row, stored)
      (pair(row) <=> stored[key(row)]).negative?
    end
  end
end
