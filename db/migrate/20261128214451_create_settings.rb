class CreateSettings < ActiveRecord::Migration[8.1]
  def change
    create_table :settings, id: :integer, default: 1 do |t|
      t.timestamptz :demo_clock

      t.check_constraint "id = 1", name: "settings_one_row"
    end
  end
end
