class IncomingEmailIngestion
  def self.recipient_addresses(data)
    values = data["received_for"].presence || data["to"]
    Array(values).filter_map do |value|
      Mail::Address.new(value.to_s).address.to_s.downcase.presence
    rescue Mail::Field::ParseError
      nil
    end
  end

  def self.receive!(data, webhook_id: nil, notify: true, conference: nil)
    raise ArgumentError, "Invalid received email data" unless data.is_a?(Hash)
    id = data.fetch("email_id") { data.fetch("id") }
    raise ArgumentError, "Invalid received email identifier" unless IncomingEmail::PROVIDER_ID.match?(id.to_s)

    addresses = recipient_addresses(data)
    conference ||= Conference.where(inbound_email_address: addresses).first
    return unless conference&.inbound_email_address.present? && addresses.include?(conference.inbound_email_address)

    received_at = Time.iso8601(data.fetch("created_at"))
    notify &&= conference.inbox_receiving_started_at.present? && received_at >= conference.inbox_receiving_started_at
    email = IncomingEmail.create_or_find_by!(provider_email_id: id) do |email|
      email.conference = conference
      email.assign_attributes(webhook_id: webhook_id, notify_organizers: notify,
        from_address: data["from"].to_s.truncate(500), subject: data["subject"].to_s.truncate(1000),
        recipients_json: addresses, message_id: data["message_id"],
        received_at: received_at)
    end
    email if email.conference_id == conference.id
  end
end
