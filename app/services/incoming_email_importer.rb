require "stringio"
require "timeout"

class IncomingEmailImporter
  class Error < StandardError; end

  def initialize(email, client: ResendReceivingClient.new)
    @email = email
    @client = client
    @token = SecureRandom.hex(24)
  end

  def call
    claimed = @email.with_lock do
      next false if @email.status == "imported" || @email.import_claim_expires_at&.future?
      @email.update!(import_claim_token: @token, import_claim_expires_at: 3.minutes.from_now)
      true
    end
    return unless claimed

    Timeout.timeout(120) do
      import_body
      metadata = import_attachments
      with_claim do
        @email.update!(status: "imported", import_error: nil, imported_at: Time.current,
          attachment_metadata_json: metadata.map { |item| item.except("download_url", "expires_at") }, import_claim_token: nil, import_claim_expires_at: nil)
      end
    end
  rescue StandardError
    IncomingEmail.where(id: @email.id, import_claim_token: @token).update_all(status: "failed",
      import_error: "Email import failed. Check receiving API access and try again.", import_claim_token: nil, import_claim_expires_at: nil, updated_at: Time.current)
    raise
  end

  private

  def with_claim
    @email.with_lock do
      raise Error, "Email import claim expired" unless @email.import_claim_token == @token && @email.import_claim_expires_at&.future?
      yield
    end
  end

  def import_body
    data = @client.email(@email.provider_email_id)
    addresses = IncomingEmailIngestion.recipient_addresses(data)
    unless data.fetch("id") == @email.provider_email_id && (@email.recipients_json & addresses).any?
      raise Error, "The received email does not match its saved recipient"
    end
    # Keep text readable if a later attachment download needs another attempt.
    with_claim { @email.update!(text_body: data["text"], html_body: data["html"], headers_json: data["headers"] || {}, message_id: data["message_id"]) }
  end

  def import_attachments
    metadata = @client.attachments(@email.provider_email_id)
    raise Error, "Too many attachments" if metadata.size > 100
    total = 0
    metadata.each do |attachment|
      size = attachment.fetch("size", 0).to_i
      total += size
      raise Error, "Attachments exceed the inbox size limit" if size > 40.megabytes || total > 50.megabytes
      next if @email.attachments.includes(:blob).any? { |file| file.blob.metadata["resend_attachment_id"] == attachment.fetch("id") }

      bytes = @client.download(attachment.fetch("download_url"))
      total += bytes.bytesize - size
      raise Error, "Attachments exceed the inbox size limit" if total > 50.megabytes
      with_claim do
        @email.attachments.attach(io: StringIO.new(bytes), filename: attachment.fetch("filename").presence || "attachment",
          content_type: "application/octet-stream", identify: false, metadata: { resend_attachment_id: attachment.fetch("id") })
      end
    end
    metadata
  end
end
