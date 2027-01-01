class DeliverInboxPushJob < ApplicationJob
  queue_as :mailers
  retry_on StandardError, wait: :polynomially_longer, attempts: 5

  def perform(id)
    delivery = InboxPushDelivery.find_by(id: id)
    return unless delivery

    token = SecureRandom.hex(24)
    claimed = delivery.with_lock do
      next false if delivery.status.in?(%w[sent skipped]) || delivery.claim_expires_at&.future?
      delivery.update!(status: "processing", claim_token: token, claim_expires_at: 2.minutes.from_now)
      true
    end
    return unless claimed

    subscription = delivery.organizer_push_subscription
    email = delivery.incoming_email
    if !subscription.active_for_notifications? || email.read_by?(subscription.user)
      finish(delivery, token, "skipped")
    else
      OrganizerWebPush.deliver(subscription, email)
      finish(delivery, token, "sent")
    end
  rescue OrganizerWebPush::Expired
    subscription&.destroy!
  rescue StandardError
    finish(delivery, token, "pending") if claimed
    raise
  end

  private

  def finish(delivery, token, status)
    InboxPushDelivery.where(id: delivery.id, claim_token: token).update_all(status: status, sent_at: status == "sent" ? Time.current : nil,
      claim_token: nil, claim_expires_at: nil, updated_at: Time.current)
  end
end
