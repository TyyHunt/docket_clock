class CheckDocketRules < ActiveRecord::Migration[8.1]
  def change
    add_check_constraint :dockets, "rule IN ('D1', 'D2', 'D3', 'D4', 'D5', 'D6', 'D7')", name: "dockets_rule"
  end
end
