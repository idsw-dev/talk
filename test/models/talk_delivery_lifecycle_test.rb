require "test_helper"

class TalkDeliveryLifecycleTest < ActiveSupport::TestCase
  setup do
    @conference = Conference.create!(name: "Lifecycle", slug: "lifecycle", timezone: "Asia/Jakarta")
    @conference.email_templates.create!(template_key: "talk_accepted", subject: "Accepted", body: "%{confirmation_url}")
    speaker = User.create!(email: "lifecycle-speaker@example.com")
    profile = speaker.create_speaker_profile!(name: "Lifecycle Speaker", bio: "Bio", location: "Jakarta")
    @proposal = @conference.proposals.create!(speaker_profile: profile, title: "Lifecycle talk")
    @proposal.update_columns(status: "submitted", submitted_at: Time.current)
    @proposal.decide!("accepted")
  end

  test "only one open invitation and one active delivery can exist" do
    invitation, = TalkInvitation.create_with_token!(proposal: @proposal)

    assert_raises ActiveRecord::RecordNotUnique do
      TalkInvitation.create_with_token!(proposal: @proposal)
    end

    EmailDelivery.create!(conference: @conference, template_key: "talk_accepted", recipient_email: "lifecycle-speaker@example.com", subject: "Accepted", body_snapshot: "Body", delivery_mode: "simulate", deliverable: invitation)
    assert_raises ActiveRecord::RecordNotUnique do
      EmailDelivery.create!(conference: @conference, template_key: "talk_accepted", recipient_email: "lifecycle-speaker@example.com", subject: "Accepted", body_snapshot: "Body", delivery_mode: "simulate", deliverable: invitation)
    end
  end

  test "sent delivery finalizes an invitation after a finalization fault" do
    invitation, = TalkInvitation.create_with_token!(proposal: @proposal)
    delivery = EmailDelivery.create!(conference: @conference, template_key: "talk_accepted", recipient_email: "lifecycle-speaker@example.com", subject: "Accepted", body_snapshot: "Body", delivery_mode: "simulate", deliverable: invitation)
    delivery.update!(status: "sent", sent_at: Time.current)
    service = EmailDeliveryService.new(conference: @conference, template_key: delivery.template_key, recipient_email: delivery.recipient_email, variables: delivery.variables_json, deliverable: invitation, retry_of: nil)
    service.define_singleton_method(:finalize_sent_delivery!) { |_delivery| raise "controlled finalization fault" }

    assert_raises RuntimeError, "controlled finalization fault" do
      service.perform!(delivery)
    end
    assert_equal "sent", delivery.reload.status
    assert_nil invitation.reload.delivered_at

    EmailDeliveryService.perform!(delivery.reload)
    assert invitation.reload.delivered_at
  end

  test "retries use the current failed delivery and stale retries are refused" do
    invitation, = TalkInvitation.create_with_token!(proposal: @proposal)
    first = failed_delivery(invitation)
    retry_delivery = EmailDeliveryService.retry!(first)
    retry_delivery.update!(status: "failed", failed_at: Time.current, error_message: "again")

    error = assert_raises(EmailDeliveryService::DeliveryError) { EmailDeliveryService.retry!(first) }
    assert_equal "This acceptance email is no longer eligible for retry", error.message
    assert_equal retry_delivery, invitation.reload.latest_delivery

    @proposal.decide!("rejected")
    error = assert_raises(EmailDeliveryService::DeliveryError) { EmailDeliveryService.retry!(retry_delivery) }
    assert_equal "This acceptance email is no longer eligible for retry", error.message
  end

  test "retry copies the original snapshots after template edits" do
    invitation, = TalkInvitation.create_with_token!(proposal: @proposal)
    first = EmailDelivery.create!(conference: @conference, template_key: "talk_accepted", recipient_email: "lifecycle-speaker@example.com", subject: "Original subject", body_snapshot: "Original body", delivery_mode: "real", provider: "resend", status: "failed", failed_at: Time.current, error_message: "controlled", variables_json: { "confirmation_url" => "https://example.test/original" }, deliverable: invitation)
    @conference.email_templates.find_by!(template_key: "talk_accepted").update!(subject: "Changed subject", body: "Changed %{confirmation_url}")

    retry_delivery = EmailDeliveryService.retry!(first)

    assert_equal "Original subject", retry_delivery.subject
    assert_equal "Original body", retry_delivery.body_snapshot
    assert_equal "real", retry_delivery.delivery_mode
    assert_equal "resend", retry_delivery.provider
    assert_equal first.id, retry_delivery.root_delivery.id
  end

  test "reconciler uses sent time, expires overdue invitations, and audits the rejection" do
    invitation, = TalkInvitation.create_with_token!(proposal: @proposal)
    sent_at = 3.days.ago
    EmailDelivery.create!(conference: @conference, template_key: "talk_accepted", recipient_email: "lifecycle-speaker@example.com", subject: "Accepted", body_snapshot: "Body", delivery_mode: "simulate", status: "sent", sent_at: sent_at, deliverable: invitation)

    2.times { ReconcileTalkInvitationDeliveriesJob.perform_now }

    invitation.reload
    assert_equal sent_at.to_i, invitation.delivered_at.to_i
    assert_equal (sent_at + 2.days).to_i, invitation.expires_at.to_i
    assert invitation.invalidated_at
    assert_equal "rejected", @proposal.reload.decision
    assert_equal 1, AuditEvent.where(action: "talk_invitation.expired", target_id: invitation.id).count
  end

  test "production schedules the sent invitation reconciler" do
    recurring = YAML.load_file(Rails.root.join("config/recurring.yml"))

    assert_equal "ReconcileTalkInvitationDeliveriesJob", recurring.dig("production", "reconcile_talk_invitation_deliveries", "class")
  end

  test "unrelated security and submission deliveries can repeat" do
    user = User.create!(email: "security-repeat@example.com")
    2.times { SecurityNotification.enqueue!(user: user, event: "passkey changed", conference: @conference, request_context: {}) }
    @conference.email_templates.create!(template_key: "submission_confirmation", subject: "Received", body: "Thanks")
    2.times do
      EmailDeliveryService.enqueue!(conference: @conference, template_key: "submission_confirmation", recipient_email: @proposal.speaker_profile.user.email, variables: {}, deliverable: @proposal)
    end

    assert_equal 2, EmailDelivery.where(template_key: "security_notification", deliverable: user).count
    assert_equal 2, EmailDelivery.where(template_key: "submission_confirmation", deliverable: @proposal).count
  end

  test "expiry then reaccept creates a fresh invitation" do
    invitation, = TalkInvitation.create_with_token!(proposal: @proposal)
    invitation.mark_delivered!
    invitation.update!(expires_at: 1.minute.ago)
    invitation.expire!
    assert_equal "rejected", @proposal.reload.decision

    @proposal.decide!("accepted")
    delivery = TalkDecisionDeliveryService.send!(proposal: @proposal, decision: "accepted")
    fresh = delivery.deliverable
    assert_not_equal invitation, fresh
    assert fresh.ready_for_delivery?
    assert invitation.invalidated_at
  end

  private

  def failed_delivery(invitation)
    EmailDelivery.create!(conference: @conference, template_key: "talk_accepted", recipient_email: "lifecycle-speaker@example.com", subject: "Accepted", body_snapshot: "Body", delivery_mode: "simulate", status: "failed", failed_at: Time.current, error_message: "controlled", deliverable: invitation)
  end
end
