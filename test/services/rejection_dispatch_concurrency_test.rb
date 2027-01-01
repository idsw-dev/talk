require "test_helper"
require "timeout"
require "tempfile"

class RejectionDispatchConcurrencyTest < ActiveSupport::TestCase
  self.use_transactional_tests = false

  setup do
    @conference = Conference.create!(name: "Dispatch boundary", slug: "dispatch-#{SecureRandom.hex(6)}", timezone: "UTC")
    @user = User.create!(email: "boundary-#{SecureRandom.hex(6)}@example.com")
    @profile = @user.create_speaker_profile!(name: "Boundary speaker", bio: "Bio", location: "Jakarta")
    @rejected = @conference.proposals.create!(speaker_profile: @profile, title: "Rejected boundary talk")
    @other = @conference.proposals.create!(speaker_profile: @profile, title: "Later accepted talk")
    [ @rejected, @other ].each { |talk| talk.update_columns(status: "submitted", submitted_at: Time.current) }
    @rejected.decide!("rejected")
    @delivery = TalkDecisionDeliveryService.send!(proposal: @rejected, decision: "rejected")
  end

  teardown do
    ids = @conference.email_deliveries.ids
    @conference.destroy!
    EmailDelivery.where(id: ids).destroy_all
    @user.destroy!
  end

  test "dispatch holds an author gate outside database writes through the captured provider call" do
    @delivery.update!(delivery_mode: "real", provider: "resend")
    capture = Tempfile.new("rejection-boundary")
    reader, writer = IO.pipe
    release_reader, release_writer = IO.pipe
    pid = fork do
      reader.close
      release_writer.close
      ActiveRecord::Base.connection_handler.clear_all_connections!
      EmailDeliveryService.define_method(:send_delivery!) do |delivery|
        raise "Provider ran inside a database transaction" if Proposal.connection.transaction_open?
        File.open(capture.path, "a") { |file| file.puts(delivery.id) }
        writer.puts("dispatching")
        writer.flush
        release_reader.gets
        { sent_at: Time.current, provider_message_id: "captured-boundary", metadata_json: {} }
      end
      EmailDeliveryService.perform!(EmailDelivery.find(@delivery.id))
      exit! 0
    end
    writer.close
    release_reader.close
    begin
      assert_equal "dispatching\n", Timeout.timeout(15) { reader.gets }
      # Even an expired database claim cannot open the acceptance/dispatch race.
      @delivery.reload.update!(delivery_claim_expires_at: 1.second.ago)
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      assert_raises(TalkAuthorDispatchGate::Busy) { @other.decide!("accepted") }
      assert_raises(TalkAuthorDispatchGate::Busy) { EmailDeliveryService.perform!(@delivery) }
      assert_operator Process.clock_gettime(Process::CLOCK_MONOTONIC) - started, :<, 2
      assert_equal "pending", @other.reload.decision
      different = User.create!(email: "unrelated-#{SecureRandom.hex(6)}@example.com")
      profile = different.create_speaker_profile!(name: "Other speaker", bio: "Bio", location: "Jakarta")
      unrelated = @conference.proposals.create!(speaker_profile: profile)
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      unrelated.decide!("accepted")
      assert_operator Process.clock_gettime(Process::CLOCK_MONOTONIC) - started, :<, 2
      # Restore the live claim so this controlled successful request can save its receipt.
      @delivery.update!(delivery_claim_expires_at: 1.minute.from_now)
    ensure
      release_writer.puts("finish")
      release_writer.close
      Process.wait(pid)
      reader.close
      different&.destroy!
    end
    assert_equal 0, $?.exitstatus
    assert_equal [ @delivery.id.to_s ], File.readlines(capture.path, chomp: true)
    assert_equal "sent", @delivery.reload.status
    @other.decide!("accepted")
    assert_equal "sent", EmailDeliveryService.perform!(@delivery).status
    assert_equal "captured-boundary", @delivery.reload.provider_message_id
  ensure
    capture&.close!
  end

  test "killed worker releases the dispatch gate and stale queued rejection skips after acceptance" do
    reader, writer = IO.pipe
    pid = fork do
      reader.close
      ActiveRecord::Base.connection_handler.clear_all_connections!
      original = EmailDeliveryService.instance_method(:claim_delivery!)
      EmailDeliveryService.define_method(:claim_delivery!) do |delivery, root|
        token = original.bind_call(self, delivery, root)
        writer.puts("claimed")
        writer.flush
        sleep 60
        token
      end
      EmailDeliveryService.perform!(EmailDelivery.find(@delivery.id))
      exit! 0
    end
    writer.close
    begin
      assert_equal "claimed\n", Timeout.timeout(15) { reader.gets }
      assert_raises(TalkAuthorDispatchGate::Busy) { @other.decide!("accepted") }
    ensure
      Process.kill("KILL", pid)
      Process.wait(pid)
      reader.close
    end
    @other.decide!("accepted")
    @delivery.reload.update!(delivery_claim_expires_at: 1.second.ago)
    assert_equal "skipped", EmailDeliveryService.perform!(@delivery).status
    assert_nil @delivery.reload.provider_accepted_at
    assert_nil @delivery.delivery_claim_token
  end

  test "an acceptance in progress prevents dispatch and the later job sees the committed decision" do
    reader, writer = IO.pipe
    pid = nil
    TalkAuthorDispatchGate.synchronize(@other) do
      pid = fork do
        reader.close
        ActiveRecord::Base.connection_handler.clear_all_connections!
        begin
          EmailDeliveryService.perform!(EmailDelivery.find(@delivery.id))
          writer.puts("unexpected dispatch")
        rescue TalkAuthorDispatchGate::Busy
          writer.puts("busy")
        end
        writer.flush
        exit! 0
      end
      writer.close
      assert_equal "busy\n", Timeout.timeout(15) { reader.gets }
      @other.update_columns(decision: "accepted", decided_at: Time.current)
    end
    Process.wait(pid)
    assert_equal 0, $?.exitstatus
    assert_equal "skipped", EmailDeliveryService.perform!(@delivery).status
  ensure
    reader&.close
  end
end
