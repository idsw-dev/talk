class AddRetryMetadataToEmailDeliveries < ActiveRecord::Migration[8.1]
  def change
    add_reference :email_deliveries, :retry_of, foreign_key: { to_table: :email_deliveries }
    add_column :email_deliveries, :variables_json, :text, null: false, default: "{}"
  end
end
