class InboxPushDelivery < ApplicationRecord
  belongs_to :incoming_email
  belongs_to :organizer_push_subscription

  validates :status, inclusion: { in: %w[pending processing sent skipped] }
  after_create_commit :enqueue_delivery

  private

  def enqueue_delivery
    DeliverInboxPushJob.perform_later(id)
  rescue StandardError => error
    Rails.logger.warn("Inbox push scheduling failed for delivery #{id}: #{error.class}")
  end
end
