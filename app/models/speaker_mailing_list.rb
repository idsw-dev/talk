class SpeakerMailingList < ApplicationRecord
  belongs_to :conference
  has_many :recipients, class_name: "SpeakerMailingRecipient", dependent: :destroy
  has_many :speaker_mailings, dependent: :destroy

  validates :name, presence: true

  def snapshot
    { "id" => id, "name" => name, "subject" => subject, "body" => body, "reply_to" => conference.inbound_email_address,
      "recipients" => recipients.order(:email).pluck(:name, :email) }
  end
end
