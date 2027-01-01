class AddGenericEmailDeliveryUniqueness < ActiveRecord::Migration[8.0]
  def change
    add_index :email_deliveries, [ :deliverable_type, :deliverable_id, :template_key ],
      unique: true, name: "index_active_generic_talk_deliveries",
      where: "status IN ('pending', 'sent') AND deliverable_type = 'Proposal' AND template_key = 'talk_generic'"
  end
end
