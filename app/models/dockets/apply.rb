module Dockets
  class Apply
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

    def call(fetch, claim_data)
      locked { write(fetch, claim_data) }
    end

    def replan
      locked { Docket.where.not(status: "retired").order(:id).each { |docket| evaluate(docket) } }
    end

    def close_passed
      locked { passed.order(:id).each { |docket| evaluate(docket) } }
    end

    def sweep_done(docket_key, seen)
      locked do
        claims = Claim.where(source: "regulations_gov", rg_docket_id: docket_key)
        dockets = holding(claims)
        claims.where.not(source_id: seen).where(gone_at: nil).update_all(gone_at: @now)
        claims.where(source_id: seen).where.not(gone_at: nil).update_all(gone_at: nil)
        dockets.each { |docket| evaluate(docket) }
      end
    end

    def window_done(seen)
      locked do
        back = Claim.where(source: "regulations_gov", source_id: seen).where.not(gone_at: nil)
        dockets = holding(back)
        back.update_all(gone_at: nil)
        dockets.each { |docket| evaluate(docket) }
        missed = Claim.where(source: "regulations_gov", gone_at: nil).where("closes_at > ?", @now).where.not(source_id: seen).where.not(rg_docket_id: nil)
        missed.distinct.order(:rg_docket_id).pluck(:rg_docket_id).grep_v(CATCH_ALL)
      end
    end

    private

    def locked
      Claim.transaction do
        Claim.with_connection do |connection|
          connection.execute("SET LOCAL lock_timeout = '30s'")
          connection.execute("SELECT pg_advisory_xact_lock(#{APPLY_LOCK_KEY})")
        end
        @now = Clock.now
        yield
      end
    end

    def write(fetch, claim_data)
      rows = newest_per_claim(claim_data.map { |data| row(fetch, data) })
      stored = stored_pairs(rows)
      matches = rows.select { |row| stored.key?(key(row)) }

      if matches.any? && matches.all? { |row| older?(row, stored) }
        fetch.update!(status: "regressed")
        return
      end

      applied = upsert(rows)
      place(Claim.where(id: applied.values).order(:source_id))
      skipped = rows.reject { |row| applied.key?(key(row)) }
      fetch.update!(
        applied_at: @now,
        records_seen: claim_data.size,
        records_applied: applied.size,
        records_unchanged: skipped.count { |row| pair(row) == stored[key(row)] },
        records_refused: skipped.count { |row| older?(row, stored) }
      )
    end

    def passed
      Docket.where(plan_closes_at: ..@now).where.not(status: %w[closed retired])
    end

    def holding(claims)
      Docket.where(id: DocketClaim.where(claim_id: claims.select(:id)).select(:docket_id)).where.not(status: "retired").order(:id).to_a
    end

    def place(claims)
      touched = claims.flat_map { |claim| link(claim) }
      (touched + passed.to_a).uniq.each do |docket|
        docket.reload
        evaluate(docket) unless docket.retired?
      end
    end

    def link(claim)
      return link_by_number(claim) if claim.source == "federal_register"

      docket, link_method = placement(claim)
      left = move(claim, docket, link_method)
      if docket && !docket.composite?
        left += adopt_copies(docket, claim)
        left.uniq.select { |held| held.composite? && !held.docket_claims.exists?(link_method: "rg_docket") }.each { |held| retire(held, docket) }
      end
      (left + [ docket ]).compact.uniq.reject(&:retired?).each { |held| link_cited(held) }
    end

    def placement(claim)
      return [ nil, nil ] unless claim.rg_docket_id
      return [ find_or_open(claim.rg_docket_id, claim), "rg_docket" ] unless claim.rg_docket_id.match?(CATCH_ALL)
      return [ nil, nil ] unless claim.fr_document_number

      holder = holder_of(claim.fr_document_number)
      holder ? [ holder, "fr_doc_num" ] : [ find_or_open("#{claim.rg_docket_id}:#{claim.fr_document_number}", claim), "rg_docket" ]
    end

    def holder_of(number)
      held = DocketClaim.where(link_method: "rg_docket").joins(:claim).where(claims: { source: "regulations_gov", fr_document_number: number })
      Docket.where(id: held.select(:docket_id)).where.not(status: "retired").order(:id).find { |docket| !docket.composite? }
    end

    def move(claim, docket, link_method)
      left = DocketClaim.where(claim: claim).where.not(docket_id: docket&.id)
      dockets = Docket.where(id: left.select(:docket_id)).to_a
      left.delete_all
      attach(docket, claim, link_method) if docket
      dockets
    end

    def adopt_copies(docket, claim)
      return [] unless claim.fr_document_number

      copies = Claim.where(source: "regulations_gov", fr_document_number: claim.fr_document_number).where.not(id: claim.id)
      copies.select { |copy| copy.rg_docket_id&.match?(CATCH_ALL) }.flat_map { |copy| move(copy, docket, "fr_doc_num") }
    end

    def retire(docket, into)
      previous = { status: docket.status, plan_closes_at: docket.plan_closes_at }
      DocketClaim.where(docket_id: docket.id).delete_all
      docket.update!(status: "retired", rule: "D1", plan_claim_id: nil, plan_closes_at: nil, plan_precision: nil, retired_into: into, evaluated_at: @now)
      record(docket, "docket.retired", previous)
    end

    def link_cited(docket)
      numbers = Claim.where(id: docket.docket_claims.where(link_method: "rg_docket").select(:claim_id)).select(:fr_document_number)
      cited = Claim.where(source: "federal_register", source_id: numbers)
      stale = docket.docket_claims.where(link_method: "fr_doc_num", claim_id: Claim.where(source: "federal_register").select(:id))
      stale.where.not(claim_id: cited.select(:id)).delete_all
      cited.each { |claim| attach(docket, claim, "fr_doc_num") }
    end

    def link_by_number(claim)
      holders = DocketClaim.where(link_method: "rg_docket").joins(:claim).where(claims: { fr_document_number: claim.fr_document_number })
      Docket.where(id: holders.select(:docket_id)).to_a.each { |docket| attach(docket, claim, "fr_doc_num") }
    end

    def find_or_open(docket_key, claim)
      docket = Docket.find_by(key: docket_key) || Docket.create!(key: docket_key, agency: claim.agency, title: claim.title, status: "no_date", rule: "D1")
      docket.update!(status: "no_date", retired_into: nil, evaluated_at: nil) if docket.retired?
      docket
    end

    def attach(docket, claim, link_method)
      docket.docket_claims.find_or_create_by!(claim: claim) { |link| link.link_method = link_method }
    end

    def evaluate(docket)
      previous = docket.evaluated_at ? { status: docket.status, plan_closes_at: docket.plan_closes_at } : { status: nil, plan_closes_at: nil }
      links = docket.docket_claims.includes(:claim)
      result = DeadlinePolicy.call(links.map { |link| policy_link(link) }, now: @now)
      links.each { |link| link.update!(set_aside_reason: result.set_asides[link.claim_id]) }
      docket.update!(
        status: result.status,
        rule: result.rule,
        plan_claim_id: result.plan_claim_id,
        plan_closes_at: result.plan_closes_at,
        plan_precision: result.plan_precision,
        evaluated_at: @now
      )
      kind = event_kind(docket, previous)
      record(docket, kind, previous) if kind
    end

    def policy_link(link)
      claim = link.claim
      DeadlinePolicy::Link.new(
        claim_id: claim.id,
        source: claim.source,
        starts_at: claim.starts_at,
        closes_at: claim.closes_at,
        precision: claim.closes_precision,
        withdrawn: claim.withdrawn,
        gone: claim.gone_at.present?,
        duplicate_posting: claim.source == "regulations_gov" && link.link_method == "fr_doc_num"
      )
    end

    def event_kind(docket, previous)
      return "docket.opened" if previous[:status].nil?
      return "docket.deadline_changed" if docket.plan_closes_at != previous[:plan_closes_at]

      "docket.status_changed" if docket.status != previous[:status]
    end

    def record(docket, kind, previous)
      Event.create!(docket_id: docket.id, kind: kind, occurred_at: @now, payload: {
        docket: {
          key: docket.key,
          agency: docket.agency,
          title: docket.title,
          status: docket.status,
          rule: docket.rule,
          plan_closes_at: docket.plan_closes_at&.utc&.iso8601,
          plan_precision: docket.plan_precision,
          retired_into: docket.retired_into&.key
        },
        previous: { status: previous[:status], plan_closes_at: previous[:plan_closes_at]&.utc&.iso8601 }
      })
    end

    def row(fetch, data)
      fetched_at = fetch.fetched_at.utc.floor(6)
      modified_at = [ data.provider_modified_at || fetched_at, fetched_at ].min.utc.floor(6)
      data.to_h.merge(provider_modified_at: modified_at, fetched_at: fetched_at, fetch_id: fetch.id)
    end

    def newest_per_claim(rows)
      rows.group_by { |row| key(row) }.map { |_key, copies| copies.max_by { |row| pair(row) } }
    end

    def stored_pairs(rows)
      return {} if rows.empty?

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
