class SpeakerMailingRecipient < ApplicationRecord
  belongs_to :speaker_mailing_list
  normalizes :email, with: ->(email) { email.to_s.strip.downcase }
  validates :email, presence: true, format: { with: URI::MailTo::EMAIL_REGEXP }, uniqueness: { scope: :speaker_mailing_list_id }
end
