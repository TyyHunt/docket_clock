class CreateApiTokens < ActiveRecord::Migration[8.1]
  def change
    create_table :api_tokens do |t|
      t.references :user, null: false, foreign_key: true
      t.text :name, null: false
      t.column :token_digest, "char(64)", null: false
      t.bigint :last_event_id
      t.timestamptz :last_used_at
      t.timestamptz :revoked_at
      t.timestamps

      t.check_constraint "token_digest ~ '^[0-9a-f]{64}$'", name: "api_tokens_token_digest"
      t.check_constraint "btrim(name) <> ''", name: "api_tokens_name"
    end

    add_index :api_tokens, :token_digest, unique: true
  end
end
