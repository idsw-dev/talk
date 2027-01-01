class InboxReply < ApplicationRecord
  belongs_to :incoming_email
  belongs_to :user, optional: true
  has_many :email_deliveries, as: :deliverable, dependent: :nullify

  validates :submission_token, :recipient_email, :subject, :body, :message_id, :thread_key, presence: true
  validates :body, length: { maximum: 20_000 }
  validates :recipient_email, format: { with: URI::MailTo::EMAIL_REGEXP }
  after_create_commit :enqueue_delivery

  def latest_delivery
    email_deliveries.max_by(&:id)
  end

  private

  def enqueue_delivery
    email_deliveries.where(status: "pending").find_each { |delivery| EmailDeliveryJob.perform_later(delivery) }
  rescue StandardError => error
    Rails.logger.warn("Inbox reply scheduling failed for reply #{id}: #{error.class}")
  end
end
