class UseZonedTimesAndTightenTokenChecks < ActiveRecord::Migration[8.1]
  def up
    %w[users sessions api_tokens].product(%w[created_at updated_at]).each do |table, column|
      change_column table, column, :timestamptz, null: false, using: "#{column} AT TIME ZONE 'UTC'"
    end
    remove_check_constraint :api_tokens, name: "api_tokens_name"
    add_check_constraint :api_tokens, "name ~ '\\S'", name: "api_tokens_name"
    add_check_constraint :api_tokens, "last_event_id >= 0", name: "api_tokens_last_event_id"
  end

  def down
    remove_check_constraint :api_tokens, name: "api_tokens_last_event_id"
    remove_check_constraint :api_tokens, name: "api_tokens_name"
    add_check_constraint :api_tokens, "btrim(name) <> ''", name: "api_tokens_name"
    %w[users sessions api_tokens].product(%w[created_at updated_at]).each do |table, column|
      change_column table, column, :datetime, null: false, using: "#{column} AT TIME ZONE 'UTC'"
    end
  end
end
