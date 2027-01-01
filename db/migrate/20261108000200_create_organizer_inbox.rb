class CreateOrganizerInbox < ActiveRecord::Migration[8.1]
  def change
    add_column :conferences, :inbound_email_address, :string
    add_column :conferences, :inbox_receiving_started_at, :datetime
    add_column :conferences, :inbox_last_synced_at, :datetime
    add_column :conferences, :inbox_sync_error, :string
    add_index :conferences, :inbound_email_address, unique: true

    create_table :incoming_emails do |t|
      t.references :conference, null: false, foreign_key: true
      t.string :provider_email_id, null: false, index: { unique: true }
      t.string :webhook_id, index: { unique: true }
      t.string :from_address
      t.string :subject
      t.text :recipients_json, null: false, default: "[]"
      t.text :headers_json, null: false, default: "{}"
      t.text :attachment_metadata_json, null: false, default: "[]"
      t.text :text_body
      t.text :html_body
      t.string :message_id
      t.string :status, null: false, default: "pending"
      t.string :import_error
      t.datetime :received_at, null: false
      t.string :import_claim_token
      t.datetime :import_claim_expires_at
      t.datetime :imported_at
      t.datetime :notifications_queued_at
      t.boolean :notify_organizers, null: false, default: true
      t.timestamps
      t.index [ :conference_id, :received_at ]
      t.index [ :status, :updated_at ]
    end

    create_table :incoming_email_reads do |t|
      t.references :incoming_email, null: false, foreign_key: true
      t.references :user, null: false, foreign_key: true
      t.timestamps
      t.index [ :incoming_email_id, :user_id ], unique: true
    end

    create_table :organizer_push_subscriptions do |t|
      t.references :conference, null: false, foreign_key: true
      t.references :user, null: false, foreign_key: true
      t.references :user_session, null: false, foreign_key: { to_table: :sessions, on_delete: :cascade }
      t.text :endpoint, null: false
      t.string :endpoint_digest, null: false
      t.string :p256dh, null: false
      t.string :auth_key, null: false
      t.string :vapid_public_key, null: false
      t.string :device_name
      t.timestamps
      t.index [ :conference_id, :user_id, :endpoint_digest ], unique: true, name: "index_push_subscriptions_on_owner_and_endpoint"
    end

    create_table :inbox_push_deliveries do |t|
      t.references :incoming_email, null: false, foreign_key: true
      t.references :organizer_push_subscription, null: false, foreign_key: { on_delete: :cascade }, index: { name: "index_inbox_push_on_subscription" }
      t.string :status, null: false, default: "pending"
      t.string :claim_token
      t.datetime :claim_expires_at
      t.datetime :sent_at
      t.timestamps
      t.index [ :incoming_email_id, :organizer_push_subscription_id ], unique: true, name: "index_inbox_push_on_email_and_subscription"
    end
  end
end
