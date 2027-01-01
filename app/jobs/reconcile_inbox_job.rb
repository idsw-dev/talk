class ReconcileInboxJob < ApplicationJob
  queue_as :mailers

  def perform
    IncomingEmail.where(thread_key: nil).find_each(&:save!)
    EmailDelivery.where(deliverable_type: "InboxReply", status: "pending").where("updated_at < ?", 5.minutes.ago).find_each { |delivery| EmailDeliveryJob.perform_later(delivery) }
    Conference.where.not(inbound_email_address: nil).find_each { |conference| SyncInboxJob.perform_later(conference.id) }
    IncomingEmail.where(status: %w[pending failed]).where("updated_at < ?", 5.minutes.ago).find_each { |email| ImportIncomingEmailJob.perform_later(email.id) }
    IncomingEmail.where(status: "imported", notify_organizers: true, notifications_queued_at: nil).find_each(&:queue_notifications)
    InboxPushDelivery.where(status: %w[pending processing]).where("updated_at < ?", 2.minutes.ago).find_each { |delivery| DeliverInboxPushJob.perform_later(delivery.id) }
  end
end
