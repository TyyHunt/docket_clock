class CreateFetches < ActiveRecord::Migration[8.1]
  def change
    create_table :fetches do |t|
      t.text :source, null: false
      t.text :request_key, null: false
      t.text :mode, null: false
      t.text :status, null: false
      t.integer :http_status
      t.text :error
      t.binary :body
      t.column :body_sha256, "char(64)"
      t.integer :records_seen, null: false, default: 0
      t.integer :records_applied, null: false, default: 0
      t.integer :records_unchanged, null: false, default: 0
      t.integer :records_refused, null: false, default: 0
      t.integer :rate_remaining
      t.timestamptz :applied_at
      t.references :replayed_from, foreign_key: { to_table: :fetches }
      t.timestamptz :fetched_at, null: false

      t.check_constraint "source IN ('federal_register', 'regulations_gov')", name: "fetches_source"
      t.check_constraint "mode IN ('window', 'sweep', 'backfill')", name: "fetches_mode"
      t.check_constraint "status IN ('ok', 'unchanged', 'failed', 'rate_limited', 'malformed', 'regressed')", name: "fetches_status"
      t.check_constraint "body IS NULL OR body_sha256 = encode(sha256(body), 'hex')", name: "fetches_body_sha256"
      t.check_constraint "(status IN ('ok', 'malformed', 'regressed')) = (body IS NOT NULL)", name: "fetches_body_by_status"
    end

    add_index :fetches, [ :source, :request_key, :fetched_at ], order: { fetched_at: :desc }, where: "body_sha256 IS NOT NULL"

    reversible do |direction|
      direction.up do
        execute <<~SQL
          CREATE FUNCTION fetches_guard() RETURNS trigger LANGUAGE plpgsql AS $$
          BEGIN
            IF TG_OP = 'DELETE' THEN
              RAISE EXCEPTION 'fetches rows are never deleted';
            END IF;

            IF NEW.body IS DISTINCT FROM OLD.body
              OR NEW.body_sha256 IS DISTINCT FROM OLD.body_sha256
              OR NEW.source IS DISTINCT FROM OLD.source
              OR NEW.request_key IS DISTINCT FROM OLD.request_key
              OR NEW.mode IS DISTINCT FROM OLD.mode
              OR NEW.fetched_at IS DISTINCT FROM OLD.fetched_at THEN
              RAISE EXCEPTION 'fetch % keeps its body, hash, source, request key, mode and fetched_at', OLD.id;
            END IF;

            IF NEW.status IS DISTINCT FROM OLD.status
              AND NOT (OLD.status = 'ok' AND NEW.status IN ('malformed', 'regressed')) THEN
              RAISE EXCEPTION 'fetch % status can only move from ok to malformed or regressed', OLD.id;
            END IF;

            IF OLD.applied_at IS NOT NULL AND NEW.applied_at IS DISTINCT FROM OLD.applied_at THEN
              RAISE EXCEPTION 'fetch % applied_at is set once', OLD.id;
            END IF;

            RETURN NEW;
          END;
          $$;

          CREATE TRIGGER fetches_guard BEFORE UPDATE OR DELETE ON fetches
            FOR EACH ROW EXECUTE FUNCTION fetches_guard();
        SQL
      end

      direction.down do
        execute "DROP TRIGGER fetches_guard ON fetches; DROP FUNCTION fetches_guard();"
      end
    end
  end
end
