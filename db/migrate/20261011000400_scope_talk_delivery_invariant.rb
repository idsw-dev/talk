class ScopeTalkDeliveryInvariant < ActiveRecord::Migration[8.1]
  def change
    remove_index :email_deliveries, name: "index_active_email_deliveries_on_deliverable_and_template"
    add_index :email_deliveries, [ :deliverable_type, :deliverable_id, :template_key ], unique: true,
      where: "status IN ('pending', 'sent') AND ((deliverable_type = 'TalkInvitation' AND template_key = 'talk_accepted') OR (deliverable_type = 'Proposal' AND template_key = 'talk_rejected'))", name: "index_active_talk_decision_deliveries"
  end
end
