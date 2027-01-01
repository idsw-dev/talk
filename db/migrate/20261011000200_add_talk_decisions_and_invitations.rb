class AddTalkDecisionsAndInvitations < ActiveRecord::Migration[8.1]
  def change
    add_column :proposals, :decision, :string, null: false, default: "pending"
    add_column :proposals, :decided_at, :datetime

    create_table :talk_invitations do |t|
      t.references :proposal, null: false, foreign_key: true
      t.references :email_delivery, foreign_key: true
      t.string :token_digest, null: false
      t.datetime :delivered_at
      t.datetime :expires_at
      t.datetime :confirmed_at
      t.datetime :invalidated_at
      t.timestamps
    end

    add_index :talk_invitations, :token_digest, unique: true
    add_index :talk_invitations, :expires_at
  end
end
