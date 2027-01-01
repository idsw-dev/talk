class SpeakerMailing < ApplicationRecord
  belongs_to :speaker_mailing_list
  has_many :email_deliveries, as: :deliverable, dependent: :nullify

  after_create_commit :dispatch_deliveries

  private

  def dispatch_deliveries
    email_deliveries.each { |delivery| EmailDeliveryJob.perform_later(delivery) }
  end
end
