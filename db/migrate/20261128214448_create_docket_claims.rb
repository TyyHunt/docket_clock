class CreateDocketClaims < ActiveRecord::Migration[8.1]
  def change
    create_table :docket_claims do |t|
      t.references :docket, null: false, foreign_key: { on_delete: :restrict }, index: false
      t.references :claim, null: false, foreign_key: { on_delete: :restrict }
      t.text :link_method, null: false
      t.text :set_aside_reason

      t.check_constraint "link_method IN ('rg_docket', 'fr_doc_num')", name: "docket_claims_link_method"
      t.check_constraint "set_aside_reason IN ('gone', 'withdrawn', 'duplicate_posting', 'no_end_date', 'ends_before_start')", name: "docket_claims_set_aside_reason"
    end

    add_index :docket_claims, [ :docket_id, :claim_id ], unique: true
  end
end
