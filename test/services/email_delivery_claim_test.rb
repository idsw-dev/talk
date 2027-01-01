require "test_helper"
require "timeout"
require "tempfile"

class EmailDeliveryClaimTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  self.use_transactional_tests = false

  setup do
    @conference = Conference.create!(name: "Delivery claims", slug: "claims-#{SecureRandom.hex(6)}", timezone: "Asia/Jakarta", submission_notification_email: "claim-organizer@example.com")
    @speaker = User.create!(email: "claim-speaker-#{SecureRandom.hex(6)}@example.com")
    profile = @speaker.create_speaker_profile!(name: "Claim speaker", bio: "Bio", location: "Jakarta")
    @invitations = 2.times.map do |index|
      proposal = @conference.proposals.create!(speaker_profile: profile, title: "Claim talk #{index}")
      proposal.decide!("accepted")
      invitation, = TalkInvitation.create_with_token!(proposal: proposal)
      invitation.mark_delivered!
      invitation
    end
    @invitations.first.respond!("accepted")
    @delivery = @invitations.first.reload.speaker_response.email_deliveries.sole
    @previous_sender = ENV["DEFAULT_FROM_EMAIL"]
  end

  teardown do
    delivery_ids = @conference.email_deliveries.ids
    @conference.destroy!
    EmailDelivery.where(id: delivery_ids).destroy_all
    @speaker.destroy!
  end

  test "a seven second captured provider in another process does not block a different talk response or send twice" do
    @delivery.update!(delivery_mode: "real", provider: "resend")
    reader, writer = IO.pipe
    capture = Tempfile.new("idsw-claim-capture")
    previous_key = ENV["RESEND_API_KEY"]
    ENV["RESEND_API_KEY"] = "controlled-test-key"
    pid = fork do
      reader.close
      ActiveRecord::Base.connection_handler.clear_all_connections!
      EmailDeliveryService.define_method(:perform_request) do |request, _uri|
        File.open(capture.path, "a") { |file| file.puts(request["Idempotency-Key"]) }
        writer.puts("sending")
        writer.flush
        sleep 7
        result = Net::HTTPOK.new("1.1", "200", "OK")
        result.instance_variable_set(:@read, true)
        result.instance_variable_set(:@body, '{"id":"captured-slow-provider"}')
        result
      end
      EmailDeliveryJob.perform_now(EmailDelivery.find(@delivery.id))
      writer.close
      exit! 0
    end
    writer.close
    begin
      assert_equal "sending\n", Timeout.timeout(15) { reader.gets }
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      assert TalkInvitation.find(@invitations.last.id).respond!("rejected")
      elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
      assert_operator elapsed, :<, 2, "Different talk response took #{elapsed} seconds"
      assert_equal "invitation rejected", @invitations.last.reload.response_label
      # A second process holds the live claim. This caller must return promptly.
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      EmailDeliveryJob.perform_now(EmailDelivery.find(@delivery.id))
      assert_operator Process.clock_gettime(Process::CLOCK_MONOTONIC) - started, :<, 2
    ensure
      Process.wait(pid)
      ENV["RESEND_API_KEY"] = previous_key
      reader.close
    end
    assert_equal 0, $?.exitstatus
    assert_equal [ "email-delivery/#{@delivery.id}" ], File.readlines(capture.path, chomp: true)
    assert_equal "sent", @delivery.reload.status
    assert_equal 1, @invitations.first.speaker_response.email_deliveries.count
  ensure
    capture&.close!
  end

  test "a killed worker retains its claim and recovery uses the same captured request after expiry" do
    @delivery.update!(delivery_mode: "real", provider: "resend")
    reader, writer = IO.pipe
    capture = Tempfile.new("idsw-crash-capture")
    previous_key = ENV["RESEND_API_KEY"]
    ENV["RESEND_API_KEY"] = "controlled-test-key"
    pid = fork do
      reader.close
      ActiveRecord::Base.connection_handler.clear_all_connections!
      EmailDeliveryService.define_method(:perform_request) do |request, _uri|
        File.open(capture.path, "a") { |file| file.puts({ key: request["Idempotency-Key"], body: request.body }.to_json) }
        result = Net::HTTPOK.new("1.1", "200", "OK")
        result.instance_variable_set(:@read, true)
        result.instance_variable_set(:@body, '{"id":"captured-before-worker-crash"}')
        result
      end
      EmailDeliveryService.define_method(:save_result!) do |_delivery, _root, _token, _result|
        writer.puts("provider accepted")
        writer.flush
        sleep 60
      end
      EmailDeliveryService.perform!(EmailDelivery.find(@delivery.id))
      exit! 0
    end
    writer.close
    begin
      assert_equal "provider accepted\n", Timeout.timeout(15) { reader.gets }
    ensure
      Process.kill("KILL", pid)
      Process.wait(pid)
      reader.close
    end
    @delivery.reload
    first_attempt = @delivery.first_provider_attempt_at
    assert @delivery.claim_active?
    assert_equal "pending", @delivery.status
    service = build_service
    requests = []
    service.define_singleton_method(:perform_request) do |request, _uri|
      requests << { "key" => request["Idempotency-Key"], "body" => request.body }
      result = Net::HTTPOK.new("1.1", "200", "OK")
      result.instance_variable_set(:@read, true)
      result.instance_variable_set(:@body, '{"id":"captured-before-worker-crash"}')
      result
    end
    service.perform!(@delivery)
    assert_empty requests
    @delivery.update!(delivery_claim_expires_at: 1.second.ago)
    assert_enqueued_with(job: EmailDeliveryJob, args: [ @delivery ]) { ReconcileTalkInvitationDeliveriesJob.perform_now }
    ENV["DEFAULT_FROM_EMAIL"] = "changed-sender@example.com"
    assert_equal "sent", service.perform!(@delivery).status
    assert_equal [ JSON.parse(File.read(capture.path)) ], requests
    assert_equal first_attempt, @delivery.reload.first_provider_attempt_at
    assert_nil @delivery.delivery_claim_token
    assert_equal "captured-before-worker-crash", @delivery.provider_message_id
  ensure
    ENV["RESEND_API_KEY"] = previous_key
    ENV["DEFAULT_FROM_EMAIL"] = @previous_sender
    capture&.close!
  end

  test "old worker results and failures cannot overwrite a replacement claim" do
    [ false, true ].each do |fail|
      @delivery.update!(delivery_claim_token: nil, delivery_claim_expires_at: nil)
      service = build_service
      service.define_singleton_method(:send_delivery!) do |record|
        EmailDelivery.find(record.id).update!(delivery_claim_token: "replacement-owner", delivery_claim_expires_at: 2.minutes.from_now)
        raise IOError, "old worker failure" if fail

        { sent_at: Time.current, metadata_json: { "simulated" => true } }
      end
      assert_equal "pending", service.perform!(@delivery).status
      @delivery.reload
      assert_equal "replacement-owner", @delivery.delivery_claim_token
      assert_nil @delivery.provider_accepted_at
      assert_nil @delivery.error_message
    end
  end

  test "result rollback preserves the committed claim and first attempt and a later retry recovers" do
    @delivery.update!(delivery_mode: "real", provider: "resend")
    service = build_service
    sends = 0
    service.define_singleton_method(:send_delivery!) do |_record|
      sends += 1
      { sent_at: Time.current, provider_message_id: "captured-rollback", metadata_json: {} }
    end
    service.define_singleton_method(:apply_receipt!) { |_record, _root| raise "controlled result rollback" }
    assert_raises(RuntimeError) { service.perform!(@delivery) }
    @delivery.reload
    first_attempt = @delivery.first_provider_attempt_at
    assert first_attempt
    assert @delivery.claim_active?
    assert_nil @delivery.provider_accepted_at
    assert_equal "pending", @delivery.status
    @delivery.update!(delivery_claim_expires_at: 1.second.ago)
    service.define_singleton_method(:apply_receipt!, EmailDeliveryService.instance_method(:apply_receipt!).bind(service))
    assert_equal "sent", service.perform!(@delivery).status
    assert_equal 2, sends
    assert_equal first_attempt, @delivery.reload.first_provider_attempt_at
  end

  test "expired claims beyond the provider retry limit fail without a send" do
    @delivery.update!(delivery_mode: "real", provider: "resend", first_provider_attempt_at: 24.hours.ago,
      delivery_claim_token: "dead-worker", delivery_claim_expires_at: 1.hour.ago)
    service = build_service
    service.define_singleton_method(:send_delivery!) { |_record| flunk "Expired provider key must not send" }
    assert service.perform!(@delivery).failed?
    assert_includes @delivery.reload.error_message, "retry window expired"
    assert_raises(EmailDeliveryService::DeliveryError) { EmailDeliveryService.retry!(@delivery) }
  end

  test "shared service keeps decision mail snapshots and claims across retry rows" do
    @conference.email_templates.create!(template_key: "talk_rejected", subject: "Original subject", body: "Original body")
    @invitations.first.proposal.decide!("rejected")
    proposal = @invitations.last.proposal
    proposal.decide!("rejected")
    root = TalkDecisionDeliveryService.send!(proposal: proposal, decision: "rejected")
    root.update!(status: "failed", failed_at: Time.current, error_message: "controlled")
    @conference.email_templates.find_by!(template_key: "talk_rejected").update!(subject: "Changed", body: "Changed")
    retry_delivery = EmailDeliveryService.retry!(root)
    assert_equal "Original subject", retry_delivery.subject
    assert_equal "Original body", retry_delivery.body_snapshot
    assert_equal root.id, retry_delivery.root_delivery.id
    root.update!(delivery_claim_token: "other-worker", delivery_claim_expires_at: 2.minutes.from_now)
    assert_equal "pending", EmailDeliveryService.perform!(retry_delivery).status
    root.update!(delivery_claim_expires_at: 1.second.ago)
    assert_equal "sent", EmailDeliveryService.perform!(retry_delivery).status
    assert root.reload.provider_accepted_at
    assert_nil root.delivery_claim_token
    assert_equal "failed", root.status
    assert_equal "sent", EmailDeliveryService.perform!(root).root_delivery.latest_attempt.status
  end

  test "the provider deadline releases the claim and records a retryable failure" do
    service = build_service
    service.define_singleton_method(:send_delivery!) do |_record|
      sleep 1
      flunk "Provider timeout did not stop the request"
    end
    previous = EmailDeliveryService::PROVIDER_TIMEOUT
    EmailDeliveryService.send(:remove_const, :PROVIDER_TIMEOUT)
    EmailDeliveryService.const_set(:PROVIDER_TIMEOUT, 0.02)
    begin
      assert service.perform!(@delivery).failed?
      assert_includes @delivery.reload.error_message, "Mail provider request timed out"
      assert_nil @delivery.delivery_claim_token
      assert_nil @delivery.provider_accepted_at
    ensure
      EmailDeliveryService.send(:remove_const, :PROVIDER_TIMEOUT)
      EmailDeliveryService.const_set(:PROVIDER_TIMEOUT, previous)
    end
  end

  test "real delivery refuses a caller transaction and rollback removes the uncommitted attempt" do
    @delivery.update!(delivery_mode: "real", provider: "resend")
    service = build_service
    service.define_singleton_method(:send_delivery!) { |_record| flunk "Network inside caller transaction" }
    EmailDelivery.transaction do
      error = assert_raises(EmailDeliveryService::DeliveryError) { service.perform!(@delivery) }
      assert_includes error.message, "caller transaction commits"
      raise ActiveRecord::Rollback
    end
    assert_nil @delivery.reload.first_provider_attempt_at
    assert_nil @delivery.delivery_claim_token
  end

  test "a delayed worker leaves an almost expired claim for recovery without starting the provider" do
    service = build_service
    original_claim = EmailDeliveryService.instance_method(:claim_delivery!).bind(service)
    service.define_singleton_method(:claim_delivery!) do |record, root|
      token = original_claim.call(record, root)
      root.update!(delivery_claim_expires_at: 10.seconds.from_now)
      token
    end
    service.define_singleton_method(:send_delivery!) { |_record| flunk "Insufficient lease time must not start provider" }
    assert_equal "pending", service.perform!(@delivery).status
    assert @delivery.reload.claim_active?
    assert_nil @delivery.provider_accepted_at
  end

  private

  def build_service
    EmailDeliveryService.new(conference: @conference, template_key: @delivery.template_key,
      recipient_email: @delivery.recipient_email, variables: @delivery.variables_json, deliverable: @delivery.deliverable, retry_of: nil)
  end
end
