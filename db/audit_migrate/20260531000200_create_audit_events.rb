class CreateAuditEvents < ActiveRecord::Migration[8.1]
  def change
    create_table :audit_events do |t|
      t.string :actor_type
      t.bigint :actor_id
      t.string :action, null: false
      t.string :target_type
      t.bigint :target_id
      t.bigint :conference_id
      t.string :request_id
      t.string :session_id
      t.string :ip_address
      t.string :user_agent
      t.text :metadata_json, null: false, default: "{}"
      t.text :before_snapshot_json
      t.text :after_snapshot_json
      t.boolean :snapshot_truncated, null: false, default: false
      t.datetime :created_at, null: false
    end

    add_index :audit_events, :conference_id
    add_index :audit_events, [ :actor_type, :actor_id ]
    add_index :audit_events, [ :target_type, :target_id ]
    add_index :audit_events, :action
    add_index :audit_events, :created_at
    add_index :audit_events, :request_id
  end
end
