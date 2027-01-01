require "test_helper"

class RejectionRecipientProtectionTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    @conference = Conference.create!(name: "Recipient protection", slug: "protection-#{SecureRandom.hex(6)}", timezone: "Asia/Jakarta")
    @user = User.create!(email: "protection-#{SecureRandom.hex(6)}@example.com")
    @profile = @user.create_speaker_profile!(name: "Same display name", bio: "Bio", location: "Jakarta")
    @rejected = talk(@conference, @profile, "Rejected talk", "rejected")
    @other = talk(@conference, @profile, "Another talk", "pending")
    TalkDecisionDeliveryService.ensure_templates!(@conference)
  end

  test "accepted organizer decision skips without invitation confirmation or a queued job" do
    @other.decide!("accepted")
    assert_no_enqueued_jobs do
      delivery = send_rejection
      assert delivery.skipped?
      assert_equal EmailDelivery::ACCEPTED_AUTHOR_REASON, delivery.error_message
      assert_equal [ @other.id ], delivery.metadata_json["accepted_proposal_ids"]
      assert_equal delivery.id, send_rejection.id
    end
    assert_equal "rejected", @rejected.reload.decision
    assert_empty @other.talk_invitations
  end

  test "pending and rejected-only siblings do not suppress mail" do
    [ "pending", "rejected" ].each do |decision|
      @other.update_columns(decision: decision)
      delivery = send_rejection
      assert_equal "pending", delivery.status
      assert_equal "sent", EmailDeliveryService.perform!(delivery).status
      delivery.destroy!
    end
  end

  test "same name or co-speaker does not establish author identity" do
    other_user = User.create!(email: "different-#{SecureRandom.hex(6)}@example.com")
    profile = other_user.create_speaker_profile!(name: @profile.name, bio: "Bio", location: "Jakarta")
    accepted = talk(@conference, profile, "Different account accepted talk", "accepted")
    accepted.co_speakers.create!(name: @profile.name, email: @user.email, bio: "Bio", affiliation: "QA")
    assert_empty @rejected.author_accepted_submissions
    assert_equal "sent", EmailDeliveryService.perform!(send_rejection).status
  end

  test "a same-owner acceptance in another conference does not suppress mail" do
    other_conference = Conference.create!(name: "Other event", slug: "other-#{SecureRandom.hex(6)}", timezone: "UTC")
    talk(other_conference, @profile, "Foreign accepted talk", "accepted")
    assert_equal "sent", EmailDeliveryService.perform!(send_rejection).status
  end

  test "a queued rejection rechecks after acceptance and never reaches the provider" do
    delivery = send_rejection
    @other.decide!("accepted")
    service = captured_service(delivery)
    assert_equal "skipped", service.perform!(delivery).status
    assert_no_enqueued_jobs(only: EmailDeliveryJob) { EmailDeliveryJob.perform_now(delivery) }
    assert_nil delivery.reload.provider_accepted_at
    assert_nil delivery.sent_at
    assert_equal "rejected", @rejected.reload.decision
  end

  test "manual retry skips a failed rejection without making a retry row or job" do
    delivery = send_rejection
    delivery.update!(status: "failed", error_message: "Captured failure", failed_at: Time.current)
    @other.decide!("accepted")
    assert_no_difference "EmailDelivery.count" do
      assert_no_enqueued_jobs do
        assert EmailDeliveryService.retry!(delivery).skipped?
      end
    end
    assert_empty delivery.retry_attempts
  end

  test "already queued manual retry and automatic retry both recheck protection" do
    root = send_rejection
    root.update!(status: "failed", error_message: "Captured failure", failed_at: Time.current)
    retry_delivery = EmailDeliveryService.retry!(root)
    @other.decide!("accepted")
    assert_equal "skipped", captured_service(retry_delivery).perform!(retry_delivery).status
    assert_equal "failed", root.reload.status
    assert_equal "skipped", captured_service(root).perform!(root).status
    assert_empty root.retry_attempts.sole.retry_attempts
  end

  test "reconciler requeues stale rejection but dispatch skips it" do
    delivery = send_rejection
    @other.decide!("accepted")
    clear_enqueued_jobs
    perform_enqueued_jobs(only: EmailDeliveryJob) { ReconcileTalkInvitationDeliveriesJob.perform_now }
    assert_equal "skipped", delivery.reload.status
    clear_enqueued_jobs
    assert_no_enqueued_jobs { ReconcileTalkInvitationDeliveriesJob.perform_now }
  end

  test "stored provider receipt and sent history take priority over new protection" do
    delivery = send_rejection
    receipt = Time.current.change(usec: 0)
    delivery.update!(provider_accepted_at: receipt, provider_message_id: "stored-receipt", provider_result_json: { "resend_id" => "stored-receipt" })
    @other.decide!("accepted")
    assert_equal "sent", captured_service(delivery).perform!(delivery).status
    assert_equal receipt, delivery.reload.sent_at
    assert_equal "stored-receipt", delivery.provider_message_id
    assert_equal "sent", captured_service(delivery).perform!(delivery).status
    assert_raises(EmailDeliveryService::DeliveryError) { EmailDeliveryService.retry!(delivery) }
  end

  test "decision change or missing proposal skips queued work safely" do
    delivery = send_rejection
    @rejected.decide!("accepted")
    assert_equal "skipped", captured_service(delivery).perform!(delivery).status
    assert_match /no longer rejected/, delivery.error_message
    @rejected.decide!("rejected")
    missing = send_rejection
    @rejected.destroy!
    missing.reload
    assert_equal "skipped", captured_service(missing).perform!(missing).status
    assert_match /no longer available/, missing.error_message
  end

  test "foreign proposal association fails closed and does not expose accepted references" do
    delivery = send_rejection
    foreign = Conference.create!(name: "Foreign event", slug: "foreign-#{SecureRandom.hex(6)}", timezone: "UTC")
    delivery.update!(conference: foreign)
    @other.decide!("accepted")
    assert_empty delivery.accepted_submission_references
    assert_equal "skipped", captured_service(delivery).perform!(delivery).status
    assert_match /another conference/, delivery.error_message
    assert_empty delivery.accepted_submission_references.filter_map(&:last)
  end

  test "organizer test bypass is explicit and never contacts a proposal owner" do
    @other.decide!("accepted")
    organizer = User.create!(email: "organizer-test-#{SecureRandom.hex(6)}@example.com")
    delivery = TalkDecisionDeliveryService.test!(conference: @conference, organizer: organizer, decision: "rejected")
    assert_equal organizer.email, delivery.recipient_email
    assert_nil delivery.deliverable
    assert_equal true, delivery.metadata_json["organizer_test"]
    assert_equal "sent", EmailDeliveryService.perform!(delivery).status
  end

  private

  def talk(conference, profile, title, decision)
    proposal = conference.proposals.create!(speaker_profile: profile, title: title)
    proposal.update_columns(status: "submitted", submitted_at: Time.current, decision: decision)
    proposal
  end

  def send_rejection
    TalkDecisionDeliveryService.send!(proposal: @rejected, decision: "rejected")
  end

  def captured_service(delivery)
    service = EmailDeliveryService.new(conference: delivery.conference, template_key: delivery.template_key,
      recipient_email: delivery.recipient_email, variables: delivery.variables_json, deliverable: delivery.deliverable, retry_of: delivery.retry_of)
    service.define_singleton_method(:send_delivery!) { |_record| flunk "Protected rejection must not reach a provider" }
    service
  end
end
