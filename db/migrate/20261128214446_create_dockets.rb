class CreateDockets < ActiveRecord::Migration[8.1]
  def change
    create_table :dockets do |t|
      t.text :key, null: false
      t.text :agency
      t.text :title
      t.text :status, null: false
      t.text :rule, null: false
      t.timestamptz :plan_closes_at
      t.text :plan_precision
      t.references :plan_claim, foreign_key: { to_table: :claims, on_delete: :restrict }, index: false
      t.references :retired_into, foreign_key: { to_table: :dockets, on_delete: :restrict }, index: false
      t.timestamptz :evaluated_at

      t.check_constraint "status IN ('agreed', 'hour_differs', 'conflict', 'single_source', 'no_date', 'closed', 'retired')", name: "dockets_status"
      t.check_constraint "plan_precision IN ('instant', 'day')", name: "dockets_plan_precision"
      t.check_constraint "(plan_closes_at IS NULL) = (plan_precision IS NULL)", name: "dockets_plan_with_precision"
      t.check_constraint "(status = 'retired') = (retired_into_id IS NOT NULL)", name: "dockets_retired_into"
    end

    add_index :dockets, :key, unique: true
    add_index :dockets, [ :status, :plan_closes_at ]
  end
end
