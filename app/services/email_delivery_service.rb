require "net/http"
require "timeout"

class EmailDeliveryService
  class DeliveryError < StandardError; end

  CLAIM_DURATION = 2.minutes
  PROVIDER_TIMEOUT = 30
  CLAIM_FINISH_MARGIN = 30


  def self.deliver!(conference:, template_key:, recipient_email:, variables:, deliverable: nil, retry_of: nil)
    new(conference: conference, template_key: template_key, recipient_email: recipient_email, variables: variables, deliverable: deliverable, retry_of: retry_of).deliver!
  end

  def self.enqueue!(conference:, template_key:, recipient_email:, variables:, deliverable: nil, retry_of: nil)
    new(conference: conference, template_key: template_key, recipient_email: recipient_email, variables: variables, deliverable: deliverable, retry_of: retry_of).enqueue!
  end

  # Persist an outbox snapshot within the caller's transaction; dispatch after commit.
  def self.prepare!(conference:, template_key:, recipient_email:, variables:, deliverable:)
    new(conference: conference, template_key: template_key, recipient_email: recipient_email,
        variables: variables, deliverable: deliverable, retry_of: nil).prepare!
  end

  def self.perform!(delivery)
    new(
      conference: delivery.conference,
      template_key: delivery.template_key,
      recipient_email: delivery.recipient_email,
      variables: delivery.variables_json,
      deliverable: delivery.deliverable,
      retry_of: delivery.retry_of
    ).perform!(delivery)
  end

  def self.retry!(delivery)
    root = delivery.root_delivery
    root.with_lock do
      delivery.reload unless delivery.equal?(root)
      if delivery.deliverable.is_a?(TalkInvitation)
        raise DeliveryError, "This acceptance email is no longer eligible for retry" unless delivery.deliverable.retryable_delivery?(delivery)
      end
      raise DeliveryError, "Only failed emails can be retried" unless delivery.failed?
      raise DeliveryError, "A retry is already pending or was sent" if root.claim_active? || root.provider_accepted_at? || root.latest_attempt.id != delivery.id
      if (reason = delivery.rejection_skip_reason)
        return delivery.skip_rejection!(reason)
      end
      raise DeliveryError, retry_window_message(delivery) if delivery.provider_retry_window_expired?

      if delivery.deliverable.is_a?(TalkInvitationResponse)
        delivery.update!(status: "pending", failed_at: nil, error_message: nil)
        EmailDeliveryJob.perform_later(delivery)
        delivery
      else
        enqueue_retry_snapshot!(delivery, delivery.deliverable)
      end
    end
  rescue ActiveRecord::RecordNotUnique
    raise DeliveryError, "A retry is already pending or was sent"
  end

  def self.retry_window_message(delivery)
    kind = delivery.deliverable_type == "TalkInvitationResponse" ? "Notification" : "Email"
    "#{kind} retry window expired. Verify the provider result before any further send."
  end

  def self.enqueue_retry_snapshot!(delivery, deliverable)
    root = delivery.root_delivery
    retry_delivery = EmailDelivery.create!(
      conference: root.conference,
      template_key: root.template_key,
      recipient_email: root.recipient_email,
      subject: root.subject,
      body_snapshot: root.body_snapshot,
      delivery_mode: root.delivery_mode,
      provider: root.provider,
      deliverable: deliverable,
      retry_of: delivery,
      status: "pending",
      metadata_json: root.metadata_json.merge("retry_of_id" => delivery.id, "root_delivery_id" => root.id),
      variables_json: root.variables_json
    )
    EmailDeliveryJob.perform_later(retry_delivery)
    retry_delivery
  end

  def initialize(conference:, template_key:, recipient_email:, variables:, deliverable:, retry_of:)
    @conference = conference
    @template_key = template_key
    @recipient_email = recipient_email
    @variables = variables.stringify_keys
    @deliverable = deliverable
    @retry_of = retry_of
  end

  def prepare!
    create_delivery!
  end

  def deliver!
    perform!(create_delivery!)
  end

  def enqueue!
    delivery = create_delivery!
    EmailDeliveryJob.perform_later(delivery)
    delivery
  end

  def perform!(delivery)
    if delivery.delivery_mode == "real" && EmailDelivery.connection.transaction_open?
      raise DeliveryError, "Email delivery must start after the caller transaction commits."
    end
    if (proposal = delivery.rejection_proposal)
      TalkAuthorDispatchGate.synchronize(proposal) { perform_under_gate!(delivery) }
    else
      perform_under_gate!(delivery)
    end
  end

  private

  def perform_under_gate!(delivery)
    root = delivery.root_delivery
    claim = claim_delivery!(delivery, root)
    return finalize_sent_delivery!(delivery) if delivery.status == "sent"
    unless claim
      latest = root.latest_attempt
      return latest.status == "sent" ? finalize_sent_delivery!(latest) : latest
    end

    expires_at = EmailDelivery.where(id: root.id, delivery_claim_token: claim).pick(:delivery_claim_expires_at)
    remaining = expires_at && expires_at - Time.current - CLAIM_FINISH_MARGIN
    return delivery.reload unless remaining && remaining > 0

    begin
      # Provider calls do not write to the primary database. The lease lasts
      # longer than the bounded request, including time to save its result.
      result = Timeout.timeout([ PROVIDER_TIMEOUT, remaining ].min, DeliveryError, "Mail provider request timed out") { send_delivery!(delivery) }
    rescue StandardError => error
      save_failure!(delivery, root, claim, error)
      return delivery.reload
    end

    save_result!(delivery, root, claim, result)
    delivery.reload
    delivery.status == "sent" ? finalize_sent_delivery!(delivery) : delivery
  end

  attr_reader :conference, :template_key, :recipient_email, :variables, :deliverable, :retry_of

  def claim_delivery!(delivery, root)
    root.with_lock do
      delivery.reload unless delivery.equal?(root)
      return if delivery.status == "sent"
      return unless delivery.status.in?(%w[pending failed])
      return if root.latest_attempt.id != delivery.id
      return if root.claim_active?
      if root.provider_accepted_at?
        apply_receipt!(delivery, root)
        return
      end
      if (reason = delivery.rejection_skip_reason)
        root.update!(delivery_claim_token: nil, delivery_claim_expires_at: nil)
        delivery.skip_rejection!(reason)
        return
      end
      if delivery.deliverable.is_a?(TalkInvitation) && !delivery.deliverable.ready_for_delivery?
        root.update!(delivery_claim_token: nil, delivery_claim_expires_at: nil)
        fail_delivery!(delivery, DeliveryError.new("This acceptance email is no longer eligible for delivery"))
        return
      end
      if delivery.provider_retry_window_expired?
        root.update!(delivery_claim_token: nil, delivery_claim_expires_at: nil)
        fail_delivery!(delivery, DeliveryError.new(self.class.retry_window_message(delivery)))
        return
      end

      token = SecureRandom.hex(24)
      root.delivery_claim_token = token
      root.delivery_claim_expires_at = Time.current + CLAIM_DURATION
      root.first_provider_attempt_at ||= Time.current if delivery.delivery_mode == "real"
      root.metadata_json = root.metadata_json.merge("from_email" => ENV.fetch("DEFAULT_FROM_EMAIL", conference.contact_email.presence || "noreply@example.com")) unless root.metadata_json["from_email"].present?
      root.save!
      delivery.update!(status: "pending", failed_at: nil, error_message: nil,
        metadata_json: delivery.metadata_json.merge("from_email" => root.metadata_json.fetch("from_email")))
      token
    end
  end

  def owns_claim?(root, token)
    root.delivery_claim_token == token && root.claim_active?
  end

  def save_result!(delivery, root, token, result)
    root.with_lock do
      return unless owns_claim?(root, token)

      root.update!(provider_accepted_at: result.fetch(:sent_at), provider_message_id: result[:provider_message_id],
        provider_result_json: result.fetch(:metadata_json), delivery_claim_token: nil, delivery_claim_expires_at: nil)
      apply_receipt!(delivery, root)
    end
  end

  def apply_receipt!(delivery, root)
    delivery.reload unless delivery.equal?(root)
    delivery.update!(status: "sent", sent_at: root.provider_accepted_at, provider_message_id: root.provider_message_id,
      failed_at: nil, error_message: nil, metadata_json: delivery.metadata_json.merge(root.provider_result_json))
  end

  def save_failure!(delivery, root, token, error)
    root.with_lock do
      return unless owns_claim?(root, token)

      root.update!(delivery_claim_token: nil, delivery_claim_expires_at: nil)
      delivery.reload unless delivery.equal?(root)
      fail_delivery!(delivery, error)
    end
  end

  def create_delivery!
    delivery_metadata = retry_of ? { "retry_of_id" => retry_of.id } : {}
    EmailDelivery.create!(
      conference: conference,
      template_key: template_key,
      recipient_email: recipient_email,
      subject: render(template.subject),
      body_snapshot: render(template.body),
      delivery_mode: delivery_mode,
      provider: provider,
      deliverable: deliverable,
      retry_of: retry_of,
      status: "pending",
      metadata_json: delivery_metadata,
      variables_json: variables
    )
  end

  def template
    @template ||= conference.email_templates.find_by!(template_key: template_key)
  end

  def delivery_mode
    ENV.fetch("EMAIL_DELIVERY_MODE", Rails.env.production? ? "real" : "simulate")
  end

  def provider
    delivery_mode == "real" ? ENV.fetch("EMAIL_PROVIDER", "resend") : nil
  end

  def render(text)
    variables.reduce(text.to_s) { |rendered, (key, value)| rendered.gsub("%{#{key}}", value.to_s) }
  end

  def send_real!(delivery)
    raise DeliveryError, "Only Resend is supported" unless delivery.provider == "resend"
    raise DeliveryError, "RESEND_API_KEY is missing" if ENV["RESEND_API_KEY"].blank?

    uri = URI("https://api.resend.com/emails")
    request = Net::HTTP::Post.new(uri)
    request["Authorization"] = "Bearer #{ENV.fetch('RESEND_API_KEY')}"
    request["Content-Type"] = "application/json"
    request["User-Agent"] = "idsw-talk/1.0"
    request["Idempotency-Key"] = "email-delivery/#{delivery.root_delivery.id}"
    request.body = {
      from: delivery.metadata_json["from_email"].presence || ENV.fetch("DEFAULT_FROM_EMAIL", conference.contact_email.presence || "noreply@example.com"),
      to: [ delivery.recipient_email ],
      subject: delivery.subject,
      text: delivery.body_snapshot
    }.tap do |payload|
      payload[:html] = delivery.metadata_json["html_body"] if delivery.metadata_json["html_body"].present?
      payload[:reply_to] = delivery.metadata_json["reply_to"] if delivery.metadata_json["reply_to"].present?
      payload[:headers] = delivery.metadata_json.fetch("headers").slice("In-Reply-To", "References", "Message-ID") if delivery.template_key == "inbox_reply"
    end.to_json

    response = perform_request(request, uri)

    if response.is_a?(Net::HTTPSuccess)
      response_body = JSON.parse(response.body)
      { sent_at: Time.current, provider_message_id: response_body["id"], metadata_json: { "resend_id" => response_body["id"] } }
    else
      raise DeliveryError, "Resend returned #{response.code}: #{response.body}"
    end
  end

  def send_delivery!(delivery)
    if delivery.delivery_mode == "simulate"
      { sent_at: Time.current, metadata_json: { "simulated" => true } }
    else
      send_real!(delivery)
    end
  end

  def finalize_sent_delivery!(delivery)
    delivery.deliverable.update!(confirmation_email_sent_at: delivery.sent_at) if delivery.deliverable.is_a?(CoSpeaker)
    delivery.deliverable.mark_delivered!(sent_at: delivery.sent_at) if delivery.deliverable.is_a?(TalkInvitation)
    AuditLog.record(action: "email_delivery.sent", target: delivery, conference: conference)
    delivery
  end

  def fail_delivery!(delivery, error)
    delivery.update(status: "failed", failed_at: Time.current, error_message: error.message) unless delivery.status == "sent"
    AuditLog.record(action: "email_delivery.failed", target: delivery, conference: conference, metadata: { error: error.message })
    delivery
  end

  def perform_request(request, uri)
    Net::HTTP.start(uri.hostname, uri.port, use_ssl: true, open_timeout: 5, read_timeout: 15, write_timeout: 10, max_retries: 0) { |http| http.request(request) }
  end
end
