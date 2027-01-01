require "test_helper"

class TalkResponseConcurrencyTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  self.use_transactional_tests = false

  setup do
    @conference = Conference.create!(name: "Concurrent responses", slug: "concurrent-#{SecureRandom.hex(6)}", timezone: "Asia/Jakarta", submission_notification_email: "concurrency-organizer@example.com")
    @speaker = User.create!(email: "concurrent-#{SecureRandom.hex(6)}@example.com")
    profile = @speaker.create_speaker_profile!(name: "Concurrent speaker", bio: "Bio", location: "Jakarta")
    @proposal = @conference.proposals.create!(speaker_profile: profile, title: "Concurrent response")
    @proposal.decide!("accepted")
    @invitation, = TalkInvitation.create_with_token!(proposal: @proposal)
    @invitation.mark_delivered!
  end

  teardown do
    @conference.destroy!
    @speaker.destroy!
  end

  test "conflicting concurrent responses commit one final choice and notification" do
    results = race(%w[accepted rejected]) do |decision|
      TalkInvitation.find(@invitation.id).respond!(decision)
    end
    assert_equal [ false, true ], results.sort_by { |result| result ? 1 : 0 }
    response = TalkInvitationResponse.find_by!(talk_invitation: @invitation)
    assert_equal 1, response.email_deliveries.count
    assert_equal "accepted", @proposal.reload.decision
    assert_equal response.decision == "accepted", @invitation.reload.confirmed_at.present?
  end

  test "expiry and response at the deadline cannot both win" do
    @invitation.update!(expires_at: Time.current)
    results = race([ :expire, :respond ]) do |action|
      invitation = TalkInvitation.find(@invitation.id)
      action == :expire ? invitation.expire! : invitation.respond!("rejected")
    end
    assert_includes results, false
    assert_equal "rejected", @proposal.reload.decision
    assert @invitation.reload.invalidated_at
    assert_nil @invitation.speaker_response
    assert_equal 0, EmailDelivery.where(deliverable_type: "TalkInvitationResponse", deliverable_id: TalkInvitationResponse.where(talk_invitation: @invitation)).count
  end

  test "duplicate mail jobs and concurrent retries use one stored delivery" do
    @invitation.respond!("accepted")
    delivery = @invitation.speaker_response.email_deliveries.sole
    delivery.update!(status: "failed", failed_at: Time.current, error_message: "controlled failure")
    results = race([ 1, 2 ]) do |_worker|
      begin
        EmailDeliveryService.retry!(EmailDelivery.find(delivery.id)).id
      rescue EmailDeliveryService::DeliveryError
        :refused
      end
    end
    assert_equal [ delivery.id, :refused ].sort_by(&:to_s), results.sort_by(&:to_s)

    sends = 0
    mutex = Mutex.new
    original = EmailDeliveryService.instance_method(:send_delivery!)
    EmailDeliveryService.define_method(:send_delivery!) do |record|
      mutex.synchronize { sends += 1 }
      original.bind_call(self, record)
    end
    begin
      race([ 1, 2 ]) { |_worker| EmailDeliveryJob.perform_now(EmailDelivery.find(delivery.id)) }
    ensure
      EmailDeliveryService.define_method(:send_delivery!, original)
    end
    assert_equal 1, sends
    assert_equal "sent", delivery.reload.status
    assert_equal 1, @invitation.speaker_response.email_deliveries.count
  end

  test "notification dispatch occurs only after a committed final response" do
    assert_no_enqueued_jobs(only: EmailDeliveryJob) do
      assert_no_difference [ "TalkInvitationResponse.count", "EmailDelivery.count" ] do
        TalkInvitation.transaction do
          assert @invitation.respond!("accepted")
          assert_equal 1, @invitation.speaker_response.email_deliveries.count
          raise ActiveRecord::Rollback
        end
      end
    end
    assert_nil @invitation.reload.confirmed_at
    assert_enqueued_jobs(1, only: EmailDeliveryJob) { assert @invitation.respond!("rejected") }
    assert_equal "invitation rejected", @invitation.reload.response_label
  end

  test "a worker interruption preserves the committed first provider attempt marker" do
    @invitation.respond!("accepted")
    delivery = @invitation.speaker_response.email_deliveries.sole
    delivery.update!(delivery_mode: "real", provider: "resend", created_at: 3.days.ago)
    service = EmailDeliveryService.new(conference: @conference, template_key: delivery.template_key,
      recipient_email: delivery.recipient_email, variables: delivery.variables_json, deliverable: delivery.deliverable, retry_of: nil)
    sends = 0
    service.define_singleton_method(:send_delivery!) do |record|
      sends += 1
      { sent_at: Time.current, metadata_json: { "simulated" => true } }
    end
    service.define_singleton_method(:finalize_sent_delivery!) { |_record| raise "controlled worker interruption" }
    assert_raises(RuntimeError) { service.perform!(delivery) }
    assert_equal 1, sends
    assert_equal "sent", delivery.reload.status
    assert delivery.provider_accepted_at
    assert_in_delta Time.current, delivery.first_provider_attempt_at, 2.seconds
    travel_to(delivery.first_provider_attempt_at + 24.hours) do
      service.define_singleton_method(:finalize_sent_delivery!) { |record| record }
      assert_equal "sent", service.perform!(delivery).status
      assert_equal 1, sends
    end
  end

  test "a decision committed after a speaker loads the talk prevents stale retraction" do
    @proposal.update_columns(status: "submitted", decision: "pending")
    loaded = Queue.new
    decided = Queue.new
    speaker = Thread.new do
      ActiveRecord::Base.connection_pool.with_connection do
        stale = Proposal.find(@proposal.id)
        assert stale.retractable_to_edit?
        loaded << true
        decided.pop
        assert_raises(ActiveRecord::RecordInvalid) { stale.retract_to_edit! }
      end
    end
    loaded.pop
    @proposal.decide!("accepted")
    decided << true
    speaker.value
    assert_equal "submitted", @proposal.reload.status
    assert_equal "accepted", @proposal.decision
  end

  private

  def race(values)
    ready = Queue.new
    start = Queue.new
    threads = values.map do |value|
      Thread.new do
        ActiveRecord::Base.connection_pool.with_connection do
          ready << true
          start.pop
          yield(value)
        end
      end
    end
    values.size.times { ready.pop }
    values.size.times { start << true }
    threads.map(&:value)
  end
end
