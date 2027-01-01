# Keep untrusted email headers bounded and never copy them directly to a send.
class InboxEmailHeaders
  class Error < StandardError; end
  MESSAGE_ID = /\A<[^<>\s]+@[^<>\s]+>\z/

  def initialize(email)
    @email = email
  end

  def header(name)
    pair = @email.headers_json.to_h.find { |key, _| key.to_s.casecmp?(name) }
    Array(pair&.last).join(", ").to_s
  end

  def self.valid_id(value)
    value.to_s if value.to_s.bytesize <= 250 && value.to_s.ascii_only? && !value.to_s.match?(/[[:cntrl:]]/) && MESSAGE_ID.match?(value.to_s)
  end

  def message_id
    self.class.valid_id(@email.message_id) || self.class.valid_id(header("message-id"))
  end

  def references
    (header("references").byteslice(0, 16_000).to_s.scrub.scan(/<[^<>\s]+>/) +
      header("in-reply-to").byteslice(0, 2_000).to_s.scrub.scan(/<[^<>\s]+>/)).filter_map { |id| self.class.valid_id(id) }.uniq
  end

  def reply_references
    ids = (references + [ message_id ]).compact.uniq
    # Retain the root plus the most recent parents, within a normal header line.
    ids.delete_at(1) while ids.join(" ").bytesize > 900 && ids.size > 2
    ids.join(" ")
  end

  def recipient
    value = header("reply-to").presence || @email.from_address.to_s
    raise Error, "The reply address is invalid." if value.match?(/[\r\n]/) || value.bytesize > 2_000
    addresses = Mail::AddressList.new(value).addresses.map(&:address)
    unless addresses.size == 1 && URI::MailTo::EMAIL_REGEXP.match?(addresses.first.to_s)
      raise Error, "A reply needs one valid sender or Reply-To address."
    end
    addresses.first
  rescue Mail::Field::ParseError
    raise Error, "The reply address is invalid."
  end

  def thread_key
    ids = references
    scope = @email.conference.incoming_emails.where.not(id: @email.id).where.not(thread_key: nil)
    known = scope.where(message_id: ids).order(:received_at, :id).pick(:thread_key) if ids.any?
    known ||= InboxReply.joins(:incoming_email).where(incoming_emails: { conference_id: @email.conference_id }, message_id: ids).pick(:thread_key) if ids.any?
    known || Digest::SHA256.hexdigest(ids.first || message_id || "provider:#{@email.provider_email_id}")
  end
end
