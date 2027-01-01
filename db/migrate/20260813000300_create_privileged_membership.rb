class CreatePrivilegedMembership < ActiveRecord::Migration[8.1]
  def change
    create_table :privileged_invitations do |t|
      t.references :conference, null: false, foreign_key: true
      t.references :invited_by, null: false, foreign_key: { to_table: :users }
      t.references :user, foreign_key: true
      t.string :email, null: false
      t.string :role, null: false
      t.string :token_digest, null: false
      t.datetime :expires_at, null: false
      t.datetime :accepted_at
      t.datetime :revoked_at
      t.timestamps
    end
    add_index :privileged_invitations, :token_digest, unique: true
    add_index :privileged_invitations, [ :conference_id, :email, :role ]

    add_reference :passkey_enrollment_links, :privileged_invitation, foreign_key: true
  end
end
