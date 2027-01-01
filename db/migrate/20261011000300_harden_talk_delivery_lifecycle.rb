class HardenTalkDeliveryLifecycle < ActiveRecord::Migration[8.1]
  def change
    add_index :email_deliveries, [ :deliverable_type, :deliverable_id, :template_key ], unique: true,
      where: "status IN ('pending', 'sent') AND ((deliverable_type = 'TalkInvitation' AND template_key = 'talk_accepted') OR (deliverable_type = 'Proposal' AND template_key = 'talk_rejected'))", name: "index_active_email_deliveries_on_deliverable_and_template"
    add_index :talk_invitations, :proposal_id, unique: true,
      where: "delivered_at IS NULL AND confirmed_at IS NULL AND invalidated_at IS NULL", name: "index_open_talk_invitation_on_proposal"
  end
end
