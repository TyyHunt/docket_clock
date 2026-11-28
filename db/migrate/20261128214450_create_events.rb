class CreateEvents < ActiveRecord::Migration[8.1]
  def change
    create_table :events do |t|
      t.references :docket, null: false, foreign_key: { on_delete: :restrict }, index: false
      t.text :kind, null: false
      t.jsonb :payload, null: false
      t.timestamptz :occurred_at, null: false

      t.check_constraint "kind IN ('docket.opened', 'docket.deadline_changed', 'docket.status_changed', 'docket.retired')", name: "events_kind"
    end

    add_index :events, [ :docket_id, :id ]

    reversible do |direction|
      direction.up do
        execute <<~SQL
          ALTER SEQUENCE events_id_seq CACHE 1;

          CREATE FUNCTION events_append_only() RETURNS trigger LANGUAGE plpgsql AS $$
          BEGIN
            RAISE EXCEPTION 'events are append-only';
          END;
          $$;

          CREATE TRIGGER events_append_only BEFORE UPDATE OR DELETE ON events
            FOR EACH ROW EXECUTE FUNCTION events_append_only();
        SQL
      end

      direction.down do
        execute "DROP TRIGGER events_append_only ON events; DROP FUNCTION events_append_only();"
      end
    end
  end
end
