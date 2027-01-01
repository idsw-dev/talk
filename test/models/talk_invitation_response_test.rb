require "test_helper"

class TalkInvitationResponseTest < ActiveSupport::TestCase
  self.use_transactional_tests = false
  include ActiveJob::TestHelper

  setup do
    @conference = Conference.create!(name: "Response", slug: "response-test", timezone: "Asia/Jakarta", submission_notification_email: "responses@example.com")
    @speaker = User.create!(email: "response-speaker@example.com")
    profile = @speaker.create_speaker_profile!(name: "Private speaker", bio: "Bio", location: "Jakarta")
    @proposal = @conference.proposals.create!(speaker_profile: profile, title: "Response talk")
    @proposal.decide!("accepted")
    @invitation, = TalkInvitation.create_with_token!(proposal: @proposal)
    @invitation.mark_delivered!
  end

  teardown do
    delivery_ids = @conference.email_deliveries.ids
    @conference.destroy!
    EmailDelivery.where(id: delivery_ids).destroy_all
    @speaker.destroy!
  end

  test "acceptance stores one notification and a final response" do
    assert @invitation.respond!("accepted")
    assert_equal "invitation accepted", @invitation.reload.response_label
    delivery = notification
    assert_equal "responses@example.com", delivery.recipient_email
    assert_includes delivery.body_snapshot, "invitation accepted"
    assert_not_includes delivery.body_snapshot, "Private speaker"
    assert_not_includes delivery.body_snapshot, "response-speaker@example.com"
    assert_not @invitation.respond!("rejected")
    assert_equal 1, @invitation.speaker_response.email_deliveries.count
    @invitation.update!(expires_at: 1.minute.ago)
    assert_not @invitation.expire!
    assert_equal "accepted", @proposal.reload.decision
  end

  test "snapshot failure rolls back the final response and permits another attempt" do
    @conference.email_templates.new(template_key: "organizer_invitation_response", subject: "", body: "bad").save!(validate: false)
    assert_raises(ActiveRecord::RecordInvalid) { @invitation.respond!("rejected") }
    assert_nil @invitation.reload.invalidated_at
    assert_nil @invitation.speaker_response
    @conference.email_templates.find_by!(template_key: "organizer_invitation_response").update!(subject: "Response")
    assert @invitation.respond!("rejected")
    assert_equal 1, TalkInvitationResponse.where(talk_invitation: @invitation).count
  end

  test "no configured recipient stores the response without mail" do
    @conference.update!(submission_notification_email: nil)
    assert_no_difference "EmailDelivery.count" do
      assert @invitation.respond!("rejected")
    end
    assert_equal "invitation rejected", @invitation.reload.response_label
    assert_equal "accepted", @proposal.reload.decision
  end

  test "dispatch fault leaves a pending outbox recovered by the recurring job" do
    assert @invitation.respond!("rejected")
    response = @invitation.speaker_response
    original = EmailDeliveryJob.method(:perform_later)
    EmailDeliveryJob.define_singleton_method(:perform_later) { |_delivery| raise "controlled queue fault" }
    begin
      response.dispatch_notification
    ensure
      EmailDeliveryJob.define_singleton_method(:perform_later, original)
    end
    assert_equal "pending", notification.status
    assert_enqueued_with(job: EmailDeliveryJob, args: [ notification ]) do
      ReconcileTalkInvitationDeliveriesJob.perform_now
    end
    2.times { EmailDeliveryJob.perform_now(notification) }
    assert_equal "sent", notification.reload.status
    assert_equal 1, response.email_deliveries.count
  end

  test "notification retries preserve snapshot and one provider key after an ambiguous failure" do
    assert @invitation.respond!("accepted")
    delivery = notification
    delivery.update!(delivery_mode: "real", provider: "resend")
    original_request = EmailDeliveryService.instance_method(:perform_request)
    original_env = ENV.to_h.slice("RESEND_API_KEY", "DEFAULT_FROM_EMAIL")
    ENV["RESEND_API_KEY"] = "controlled-key"
    requests = []
    EmailDeliveryService.define_method(:perform_request) do |request, _uri|
      requests << request
      raise IOError, "controlled lost provider response" if requests.size == 1
      result = Net::HTTPOK.new("1.1", "200", "OK")
      result.instance_variable_set(:@read, true)
      result.instance_variable_set(:@body, '{"id":"controlled-response-mail"}')
      result
    end
    begin
      assert_enqueued_with(job: EmailDeliveryJob, args: [ delivery ]) { EmailDeliveryJob.perform_now(delivery) }
      assert delivery.reload.failed?
      ENV["DEFAULT_FROM_EMAIL"] = "changed-sender@example.com"
      @conference.update!(submission_notification_email: "changed@example.com")
      @conference.email_templates.find_by!(template_key: "organizer_invitation_response").update!(subject: "Changed", body: "Changed")
      assert_equal delivery, EmailDeliveryService.retry!(delivery)
      assert_raises(EmailDeliveryService::DeliveryError) { EmailDeliveryService.retry!(delivery) }
      EmailDeliveryService.perform!(delivery)
      EmailDeliveryService.perform!(delivery)
      assert_equal 2, requests.size
      assert_equal [ "email-delivery/#{delivery.id}" ], requests.map { |request| request["Idempotency-Key"] }.uniq
      assert_equal requests.first.body, requests.last.body
      assert_equal [ "responses@example.com" ], JSON.parse(requests.last.body).fetch("to")
      assert_equal "sent", delivery.reload.status
      assert_raises(EmailDeliveryService::DeliveryError) { EmailDeliveryService.retry!(delivery) }
    ensure
      EmailDeliveryService.define_method(:perform_request, original_request)
      ENV["RESEND_API_KEY"] = original_env["RESEND_API_KEY"]
      ENV["DEFAULT_FROM_EMAIL"] = original_env["DEFAULT_FROM_EMAIL"]
    end
  end

  test "database prevents a second response or notification even after a failed send" do
    @invitation.respond!("accepted")
    response = @invitation.speaker_response
    assert_raises(ActiveRecord::RecordNotUnique) { response.dup.save! }
    delivery = notification
    delivery.update!(status: "failed", error_message: "controlled")
    assert_raises(ActiveRecord::RecordNotUnique) { delivery.dup.save! }
  end

  test "expired provider retry window refuses manual retries and queued jobs without sending" do
    @invitation.respond!("rejected")
    delivery = notification
    delivery.update!(delivery_mode: "real", provider: "resend", status: "failed", first_provider_attempt_at: 24.hours.ago, error_message: "uncertain result")
    error = assert_raises(EmailDeliveryService::DeliveryError) { EmailDeliveryService.retry!(delivery) }
    assert_includes error.message, "Verify the provider result"
    service = EmailDeliveryService.new(conference: @conference, template_key: delivery.template_key,
      recipient_email: delivery.recipient_email, variables: delivery.variables_json, deliverable: delivery.deliverable, retry_of: nil)
    service.define_singleton_method(:perform_request) { |_request, _uri| flunk "Expired key must not send" }
    assert service.perform!(delivery).failed?
    assert_includes delivery.reload.error_message, "Notification retry window expired"
  end

  test "legacy accepted invitations show the exact label without historical mail" do
    @invitation.update!(confirmed_at: Time.current)
    assert_equal "invitation accepted", @invitation.response_label
    assert_no_difference [ "EmailDelivery.count", "TalkInvitationResponse.count" ] do
      assert_not @invitation.respond!("rejected")
    end
  end

  private

  def notification
    @invitation.reload.speaker_response.email_deliveries.sole
  end
end
