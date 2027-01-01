module Organizer
  class InboxSyncsController < BaseController
    def create
      if current_conference.inbound_email_address.blank? || !ResendReceivingClient.new.configured?
        return redirect_to edit_organizer_inbox_settings_path, alert: "Set the receiving address and receiving API access first."
      end
      SyncInboxJob.perform_later(current_conference.id, backfill: true)
      redirect_to organizer_incoming_emails_path, notice: "Existing email import queued. Historical messages will not send push alerts."
    end
  end
end
