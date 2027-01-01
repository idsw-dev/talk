class IncomingEmailRead < ApplicationRecord
  belongs_to :incoming_email
  belongs_to :user
  validates :user_id, uniqueness: { scope: :incoming_email_id }
end
