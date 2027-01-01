class ReconcileTalkInvitationDeliveriesJob < ApplicationJob
  queue_as :default

  def perform
    TalkInvitation.reconcile_sent_deliveries!
    EmailDelivery.where(status: "pending").find_each do |delivery|
      EmailDeliveryJob.perform_later(delivery)
    end
  end
end
