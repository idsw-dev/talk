class CoSpeaker < ApplicationRecord
  belongs_to :proposal

  validates :name, presence: true
  validates :email, format: { with: URI::MailTo::EMAIL_REGEXP }, allow_blank: true
end
