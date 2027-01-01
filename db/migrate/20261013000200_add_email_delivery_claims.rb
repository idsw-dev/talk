class AddEmailDeliveryClaims < ActiveRecord::Migration[8.1]
  def change
    add_column :email_deliveries, :delivery_claim_token, :string
    add_column :email_deliveries, :delivery_claim_expires_at, :datetime
    add_column :email_deliveries, :provider_accepted_at, :datetime
    add_column :email_deliveries, :provider_result_json, :text, null: false, default: "{}"
  end
end
