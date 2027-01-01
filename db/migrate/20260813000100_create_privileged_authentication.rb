class CreatePrivilegedAuthentication < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :webauthn_user_handle, :string
    add_index :users, :webauthn_user_handle, unique: true

    add_column :sessions, :privileged_elevated_at, :datetime
    add_column :sessions, :step_up_verified_at, :datetime
    add_column :sessions, :step_up_operation, :string

    create_table :passkey_credentials do |t|
      t.references :user, null: false, foreign_key: true
      t.string :name, null: false
      t.text :webauthn_id, null: false
      t.text :public_key, null: false
      t.integer :sign_count, null: false, default: 0
      t.text :transports_json, null: false, default: "[]"
      t.datetime :last_used_at
      t.timestamps
    end
    add_index :passkey_credentials, :webauthn_id, unique: true

    create_table :passkey_ceremonies do |t|
      t.references :user, null: false, foreign_key: true
      t.references :user_session, null: false, foreign_key: { to_table: :sessions, on_delete: :cascade }
      t.string :operation, null: false
      t.text :challenge, null: false
      t.datetime :expires_at, null: false
      t.datetime :consumed_at
      t.timestamps
    end
    add_index :passkey_ceremonies, :expires_at
    add_index :passkey_ceremonies, [ :user_session_id, :operation, :consumed_at ], name: "idx_passkey_ceremonies_for_verification"

    create_table :passkey_enrollment_links do |t|
      t.references :user, null: false, foreign_key: true
      t.string :purpose, null: false
      t.string :token_digest, null: false
      t.datetime :expires_at, null: false
      t.datetime :used_at
      t.timestamps
    end
    add_index :passkey_enrollment_links, :token_digest, unique: true
    add_index :passkey_enrollment_links, :expires_at
  end
end
