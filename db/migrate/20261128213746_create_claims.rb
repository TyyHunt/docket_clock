class CreateClaims < ActiveRecord::Migration[8.1]
  def change
    create_table :claims do |t|
      t.text :source, null: false
      t.text :source_id, null: false
      t.text :agency, null: false
      t.text :rg_docket_id
      t.text :fr_document_number
      t.text :title
      t.text :document_type
      t.text :subtype
      t.timestamptz :starts_at
      t.timestamptz :closes_at
      t.text :closes_precision
      t.text :closes_raw
      t.text :closes_note
      t.boolean :withdrawn, null: false, default: false
      t.timestamptz :gone_at
      t.timestamptz :provider_modified_at, null: false
      t.timestamptz :fetched_at, null: false
      t.references :fetch, null: false, foreign_key: true, index: false

      t.check_constraint "source IN ('federal_register', 'regulations_gov')", name: "claims_source"
      t.check_constraint "closes_precision IN ('instant', 'day')", name: "claims_closes_precision"
      t.check_constraint "(closes_at IS NULL) = (closes_precision IS NULL)", name: "claims_closes_at_with_precision"
      t.check_constraint "closes_precision IS DISTINCT FROM 'day' OR (closes_at AT TIME ZONE 'America/New_York')::time = TIME '23:59:59'", name: "claims_day_closes_at_end_of_day"
      t.check_constraint "closes_note IN ('time_not_read')", name: "claims_closes_note"
    end

    add_index :claims, [ :source, :source_id ], unique: true
    add_index :claims, :fr_document_number, where: "fr_document_number IS NOT NULL"
    add_index :claims, :rg_docket_id
  end
end
