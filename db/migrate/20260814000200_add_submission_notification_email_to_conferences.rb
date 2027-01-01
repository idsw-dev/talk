class AddSubmissionNotificationEmailToConferences < ActiveRecord::Migration[8.1]
  def change
    add_column :conferences, :submission_notification_email, :string
  end
end
