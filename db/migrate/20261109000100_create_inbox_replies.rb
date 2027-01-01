class CreateInboxReplies < ActiveRecord::Migration[8.1]
  def change
    add_column :incoming_emails, :thread_key, :string
    add_index :incoming_emails, [ :conference_id, :thread_key ]
    create_table :inbox_replies do |t|
      t.references :incoming_email, null: false, foreign_key: true
      t.references :user, foreign_key: true
      t.string :submission_token, null: false, index: { unique: true }
      t.string :recipient_email, null: false
      t.string :subject, null: false
      t.text :body, null: false
      t.string :message_id, null: false, index: { unique: true }
      t.string :thread_key, null: false, index: true
      t.timestamps
    end
  end
end
