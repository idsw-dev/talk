class SyncInboxJob < ApplicationJob
  queue_as :mailers
  retry_on StandardError, wait: :polynomially_longer, attempts: 5

  def perform(conference_id, cursor: nil, backfill: false, expected_address: nil)
    conference = Conference.find_by(id: conference_id)
    return unless conference&.inbound_email_address.present?

    expected_address ||= conference.inbound_email_address
    return unless conference.inbound_email_address == expected_address

    page = ResendReceivingClient.new.list(after: cursor)
    rows = page.fetch("data")
    rows.each do |data|
      next unless IncomingEmailIngestion.recipient_addresses(data).include?(conference.inbound_email_address)
      IncomingEmailIngestion.receive!(data, notify: !backfill, conference: conference)
    end
    if page["has_more"]
      next_cursor = rows.last&.fetch("id")
      raise ResendReceivingClient::Error, "Invalid email pagination" if next_cursor.blank? || next_cursor == cursor
      self.class.perform_later(conference_id, cursor: next_cursor, backfill: backfill, expected_address: expected_address)
    else
      conference.with_lock do
        conference.update!(inbox_last_synced_at: Time.current, inbox_sync_error: nil) if conference.inbound_email_address == expected_address
      end
    end
  rescue StandardError
    conference&.update!(inbox_sync_error: "Inbox sync failed. Check the receiving API key and try again.")
    raise
  end
end
