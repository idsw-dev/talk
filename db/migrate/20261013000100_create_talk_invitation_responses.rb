class CreateTalkInvitationResponses < ActiveRecord::Migration[8.1]
  def change
    add_column :email_deliveries, :first_provider_attempt_at, :datetime

    create_table :talk_invitation_responses do |t|
      t.references :talk_invitation, null: false, foreign_key: true, index: { unique: true }
      t.string :decision, null: false
      t.datetime :responded_at, null: false
      t.timestamps
    end
    add_check_constraint :talk_invitation_responses, "decision IN ('accepted', 'rejected')", name: "talk_response_decision"
    add_index :email_deliveries, [ :deliverable_type, :deliverable_id ], unique: true,
      where: "deliverable_type = 'TalkInvitationResponse'", name: "index_one_email_on_talk_response"
  end
end
