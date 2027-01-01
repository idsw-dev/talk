require "test_helper"
require_relative "../support/inbox_test_support"

class OrganizerInboxServiceTest < ActiveSupport::TestCase
  include InboxTestSupport
  include ActiveJob::TestHelper

  setup do
    setup_inbox_environment
    @conference = make_inbox_conference
  end
  teardown { restore_inbox_environment }

  test "webhook verifier accepts the published Svix reference signature and rotated signature list" do
    travel_to Time.at(1731705121) do
      ENV["RESEND_WEBHOOK_SECRET"] = "whsec_plJ3nmyCDGBKInavdOK15jsl"
      headers = { "svix-id" => "msg_loFOjxBNrRLzqYUf", "svix-timestamp" => "1731705121",
        "svix-signature" => "v2,ignored v1,wrong v1,rAvfW3dJ/X/qxhsaXPOyyCGmRKsaKWcsNccKXlIktD0=" }
      ResendWebhookVerifier.verify!(body: '{"event_type":"ping","data":{"success":true}}', headers: headers)
      assert_raises(ResendWebhookVerifier::InvalidSignature) { ResendWebhookVerifier.verify!(body: "changed", headers: headers) }
    end
  end

  test "import saves body headers and protected attachment bytes exactly once" do
    data = inbox_data
    email = IncomingEmailIngestion.receive!(data)
    files = [ { "id" => SecureRandom.uuid, "filename" => "slides.pdf", "size" => 21, "download_url" => "https://download.example.com/file?signature=secret", "expires_at" => "later" } ]
    client = InboxTestSupport::ReceivingClient.new(data, files: files)
    IncomingEmailImporter.new(email, client: client).call
    assert_equal "imported", email.reload.status
    assert_equal "Hello organizers", email.text_body
    assert_equal data.fetch("html"), email.html_body
    assert_equal data.fetch("headers"), email.headers_json
    assert_equal "fake attachment bytes", email.attachments.first.download
    assert_equal 1, email.attachments.count
    assert_not_includes email.attachment_metadata_json.to_json, "signature=secret"
    IncomingEmailImporter.new(email, client: client).call
    assert_equal 1, client.downloads.values.sum
    assert_equal 1, client.requests.size
  end

  test "failed attachment downloads retain readable body and retries avoid duplicate files" do
    data = inbox_data
    email = IncomingEmailIngestion.receive!(data)
    files = [ "one", "two" ].map { |name| { "id" => SecureRandom.uuid, "filename" => "#{name}.pdf", "size" => 21, "download_url" => "https://download.example.com/#{name}" } }
    client = InboxTestSupport::ReceivingClient.new(data, files: files)
    client.fail_url = files.last.fetch("download_url")
    assert_raises(ResendReceivingClient::Error) { IncomingEmailImporter.new(email, client: client).call }
    assert_equal "failed", email.reload.status
    assert_equal "Hello organizers", email.text_body
    assert_nil email.import_claim_token
    assert_equal 1, email.attachments.count
    client.fail_url = nil
    IncomingEmailImporter.new(email, client: client).call
    assert_equal "imported", email.reload.status
    assert_equal 2, email.attachments.count
    assert_equal 1, client.downloads.fetch(files.first.fetch("download_url"))
  end

  test "active claims and changed recipients cannot import the wrong content" do
    data = inbox_data
    email = IncomingEmailIngestion.receive!(data)
    email.update!(import_claim_token: "another-worker", import_claim_expires_at: 1.minute.from_now)
    client = InboxTestSupport::ReceivingClient.new(data)
    IncomingEmailImporter.new(email, client: client).call
    assert_empty client.requests
    email.update!(import_claim_expires_at: 1.minute.ago)
    client.data = data.merge("to" => [ "foreign@example.com" ])
    assert_raises(IncomingEmailImporter::Error) { IncomingEmailImporter.new(email, client: client).call }
    assert_equal "failed", email.reload.status
    assert_nil email.text_body
  end

  test "a stale importer cannot overwrite another worker's claim" do
    data = inbox_data
    email = IncomingEmailIngestion.receive!(data)
    client = InboxTestSupport::ReceivingClient.new(data)
    client.define_singleton_method(:email) do |_id|
      email.update!(import_claim_token: "replacement-worker", import_claim_expires_at: 3.minutes.from_now)
      data
    end
    assert_raises(IncomingEmailImporter::Error) { IncomingEmailImporter.new(email, client: client).call }
    assert_equal "replacement-worker", email.reload.import_claim_token
    assert_nil email.text_body
    assert_equal "pending", email.status
  end

  test "the same provider email cannot move to another conference after an address change" do
    data = inbox_data
    original = IncomingEmailIngestion.receive!(data)
    @conference.update!(inbound_email_address: nil)
    other = Conference.create!(name: "Next", slug: "next-inbox", timezone: "Asia/Jakarta", inbound_email_address: "cfp@example.com")
    assert_nil IncomingEmailIngestion.receive!(data, conference: other)
    assert_equal @conference, original.reload.conference
    assert_equal 1, IncomingEmail.count
  end

  test "historical sync paginates and does not enable alerts for old mail" do
    data = inbox_data
    next_data = inbox_data
    client = InboxTestSupport::ReceivingClient.new(data)
    client.pages = { nil => { "data" => [ data ], "has_more" => true }, data.fetch("id") => { "data" => [ next_data ], "has_more" => false } }
    ResendReceivingClient.stub(:new, client) do
      assert_enqueued_with(job: SyncInboxJob, args: [ @conference.id, { cursor: data.fetch("id"), backfill: true, expected_address: @conference.inbound_email_address } ]) { SyncInboxJob.perform_now(@conference.id, backfill: true) }
      SyncInboxJob.perform_now(@conference.id, cursor: data.fetch("id"), backfill: true)
    end
    assert_equal 2, IncomingEmail.count
    assert_not IncomingEmail.where(notify_organizers: true).exists?
    assert @conference.reload.inbox_last_synced_at
    assert_equal [ nil, data.fetch("id") ], client.requests
  end

  test "regular sync scans past known newer mail to recover gaps on later pages" do
    known = inbox_data
    IncomingEmailIngestion.receive!(known)
    data = inbox_data
    missing = inbox_data
    client = InboxTestSupport::ReceivingClient.new(data)
    client.pages = { nil => { "data" => [ data, known ], "has_more" => true },
      known.fetch("id") => { "data" => [ missing ], "has_more" => false } }
    clear_enqueued_jobs
    ResendReceivingClient.stub(:new, client) do
      assert_enqueued_with(job: SyncInboxJob, args: [ @conference.id, { cursor: known.fetch("id"), backfill: false, expected_address: @conference.inbound_email_address } ]) { SyncInboxJob.perform_now(@conference.id) }
      SyncInboxJob.perform_now(@conference.id, cursor: known.fetch("id"), expected_address: @conference.inbound_email_address)
    end
    assert_equal 3, IncomingEmail.count
    assert IncomingEmail.find_by!(provider_email_id: missing.fetch("id")).notify_organizers?
    assert_equal [ nil, known.fetch("id") ], client.requests
  end

  test "scheduled historical recovery is quiet and queued pages stop after an address change" do
    old = inbox_data.merge("created_at" => 1.day.ago.iso8601(6))
    fresh = inbox_data
    client = InboxTestSupport::ReceivingClient.new(old)
    client.pages = { nil => { "data" => [ fresh, old ], "has_more" => false } }
    ResendReceivingClient.stub(:new, client) { SyncInboxJob.perform_now(@conference.id) }
    assert_not IncomingEmail.find_by!(provider_email_id: old.fetch("id")).notify_organizers?
    assert IncomingEmail.find_by!(provider_email_id: fresh.fetch("id")).notify_organizers?
    @conference.update!(inbound_email_address: "changed@example.com")
    assert_nil @conference.inbox_last_synced_at
    client.requests.clear
    ResendReceivingClient.stub(:new, client) { SyncInboxJob.perform_now(@conference.id, cursor: old.fetch("id"), expected_address: "cfp@example.com") }
    assert_empty client.requests
    old_for_new_address = inbox_data(to: "changed@example.com").merge("created_at" => 1.hour.ago.iso8601(6))
    assert_not IncomingEmailIngestion.receive!(old_for_new_address).notify_organizers?
  end

  test "notification outbox sends once per active device and ignores historical mail" do
    configure_test_vapid
    subscription = push_subscription(@conference)
    email = incoming_email(@conference)
    email.update!(status: "imported", imported_at: Time.current)
    email.queue_notifications
    email.queue_notifications
    assert_equal 1, email.inbox_push_deliveries.count
    delivery = email.inbox_push_deliveries.first
    calls = []
    OrganizerWebPush.stub(:deliver, ->(device, message) { calls << [ device.id, message.id ] }) do
      DeliverInboxPushJob.perform_now(delivery.id)
      DeliverInboxPushJob.perform_now(delivery.id)
    end
    assert_equal [ [ subscription.id, email.id ] ], calls
    assert_equal "sent", delivery.reload.status
    historical = incoming_email(@conference, notify: false)
    historical.update!(status: "imported", imported_at: Time.current)
    historical.queue_notifications
    assert_empty historical.inbox_push_deliveries
  end

  test "revoked sessions lost organizer access and read mail do not generate push" do
    configure_test_vapid
    subscription = push_subscription(@conference)
    email = incoming_email(@conference)
    email.update!(status: "imported", imported_at: Time.current)
    delivery = email.inbox_push_deliveries.first
    subscription.user_session.revoke!
    OrganizerWebPush.stub(:deliver, ->(*) { flunk "Revoked sessions must not receive push" }) { DeliverInboxPushJob.perform_now(delivery.id) }
    assert_equal "skipped", delivery.reload.status
    subscription.user_session.update!(revoked_at: nil)
    other = User.create!(email: "remaining@example.com")
    other.ensure_role!(:organizer, @conference)
    subscription.user.user_roles.where(role: "organizer").destroy_all
    assert_not subscription.reload.active_for_notifications?
    subscription.user.ensure_role!(:organizer, @conference)
    another = incoming_email(@conference)
    another.update!(status: "imported", imported_at: Time.current)
    another.incoming_email_reads.create!(user: subscription.user)
    OrganizerWebPush.stub(:deliver, ->(*) { flunk "Read mail does not need push" }) { DeliverInboxPushJob.perform_now(another.inbox_push_deliveries.first.id) }
    assert_equal "skipped", another.inbox_push_deliveries.first.reload.status
  end

  test "expired endpoints are removed and failed push attempts remain retryable" do
    configure_test_vapid
    subscription = push_subscription(@conference)
    email = incoming_email(@conference)
    email.update!(status: "imported", imported_at: Time.current)
    delivery = email.inbox_push_deliveries.first
    OrganizerWebPush.stub(:deliver, ->(*) { raise OrganizerWebPush::Error, "Controlled failure" }) do
      assert_raises(OrganizerWebPush::Error) { DeliverInboxPushJob.new.perform(delivery.id) }
    end
    assert_equal "pending", delivery.reload.status
    assert_nil delivery.claim_token
    OrganizerWebPush.stub(:deliver, ->(*) { raise OrganizerWebPush::Expired }) { DeliverInboxPushJob.perform_now(delivery.id) }
    assert_not OrganizerPushSubscription.exists?(subscription.id)
  end

  test "push payload is generic encrypted and bound to configured VAPID identity" do
    configure_test_vapid
    subscription = push_subscription(@conference)
    email = incoming_email(@conference, subject: "Confidential speaker travel")
    captured = nil
    SafeHttpClient.stub(:request, ->(_uri, request, **_options) { captured = request; SafeHttpClient::Response.new(code: 201, body: "", headers: {}) }) do
      OrganizerWebPush.deliver(subscription, email)
    end
    assert_equal "aes128gcm", captured["Content-Encoding"]
    assert_match /\Avapid t=/, captured["Authorization"]
    assert_equal "300", captured["Ttl"]
    assert_not_includes captured.body, "Confidential speaker travel"
    subscription.update!(vapid_public_key: "old-key")
    assert_raises(OrganizerWebPush::Expired) { OrganizerWebPush.deliver(subscription, email) }
  end

  test "push endpoints cannot select arbitrary servers or malformed encryption keys" do
    configure_test_vapid
    subscription = push_subscription(@conference)
    [ "http://fcm.googleapis.com/path", "https://localhost/", "https://fcm.googleapis.com.evil.example/path", "https://user:pass@fcm.googleapis.com/path", "https://fcm.googleapis.com:8443/path", "https://fcm.googleapis.com/path#fragment" ].each do |endpoint|
      subscription.endpoint = endpoint
      assert_not subscription.valid?, endpoint
    end
    subscription.assign_attributes(endpoint: "https://fcm.googleapis.com/path", auth_key: "bad")
    assert_not subscription.valid?
  end

  test "expired session pruning cascades device subscriptions and push rows" do
    configure_test_vapid
    subscription = push_subscription(@conference)
    email = incoming_email(@conference)
    email.update!(status: "imported", imported_at: Time.current)
    subscription.user_session.update!(expires_at: 60.days.ago, updated_at: 60.days.ago)
    UserSession.prune_expired_and_revoked!
    assert_not OrganizerPushSubscription.exists?(subscription.id)
    assert_empty InboxPushDelivery.all
  end

  test "HTTP requests reject private mixed and special-use network addresses" do
    [ "127.0.0.1", "10.0.0.1", "169.254.169.254", "100.100.100.100", "192.168.1.1", "::1", "::ffff:127.0.0.1", "fd00:ec2::254", "64:ff9b::7f00:1", "2002:7f00:1::", "2001:db8::1" ].each do |address|
      assert_not SafeHttpClient.public_address?(address), address
    end
    assert SafeHttpClient.public_address?("93.184.216.34")
    assert SafeHttpClient.public_address?("2606:4700::1111")
    uri = URI("https://fcm.googleapis.com/path")
    Resolv.stub(:getaddresses, [ "93.184.216.34", "127.0.0.1" ]) do
      assert_raises(SafeHttpClient::Error) { SafeHttpClient.request(uri, Net::HTTP::Get.new(uri)) }
    end
    assert_raises(SafeHttpClient::Error) { SafeHttpClient.request(URI("http://example.com/"), Net::HTTP::Get.new("/")) }
  end

  test "HTTP pins the resolved address disables proxies and limits streamed bytes" do
    uri = URI("https://download.example.com/file")
    response = Object.new
    response.define_singleton_method(:code) { "200" }
    response.define_singleton_method(:to_hash) { { "content-type" => [ "application/octet-stream" ] } }
    response.define_singleton_method(:read_body) { |&block| block.call("abc"); block.call("def") }
    connection = Struct.new(:ipaddr, :use_ssl, :open_timeout, :read_timeout, :write_timeout, :max_retries).new
    connection.define_singleton_method(:start) { |&block| block.call }
    connection.define_singleton_method(:request) { |_request, &block| block.call(response) }
    factory = ->(host, port, proxy) do
      assert_equal "download.example.com", host
      assert_equal 443, port
      assert_nil proxy
      connection
    end
    Resolv.stub(:getaddresses, [ "93.184.216.34" ]) do
      Net::HTTP.stub(:new, factory) do
        result = SafeHttpClient.request(uri, Net::HTTP::Get.new(uri), limit: 6)
        assert_equal "abcdef", result.body
        assert_equal "93.184.216.34", connection.ipaddr
        assert connection.use_ssl
        assert_equal 0, connection.max_retries
        assert_raises(SafeHttpClient::Error) { SafeHttpClient.request(uri, Net::HTTP::Get.new(uri), limit: 5) }
      end
    end
  end

  test "invalid VAPID pairs and contact URIs cannot enable subscriptions" do
    configure_test_vapid
    assert OrganizerWebPush.configured?
    ENV["VAPID_SUBJECT"] = "invalid contact"
    assert_not OrganizerWebPush.configured?
    ENV["VAPID_SUBJECT"] = "mailto:organizer@example.com"
    ENV["VAPID_PRIVATE_KEY"] = WebPush.generate_key.private_key
    assert_not OrganizerWebPush.configured?
    ENV["VAPID_PUBLIC_KEY"] = "bad"
    assert_not OrganizerWebPush.configured?
  end

  test "receiving API uses read credentials and strips provider error bodies" do
    ENV["RESEND_RECEIVING_API_KEY"] = "test-receiving-key"
    captured = nil
    data = inbox_data
    SafeHttpClient.stub(:request, ->(uri, request, **_options) { captured = [ uri, request ]; SafeHttpClient::Response.new(code: 200, body: data.to_json, headers: {}) }) do
      assert_equal data, ResendReceivingClient.new.email(data.fetch("id"))
    end
    assert_equal "api.resend.com", captured.first.host
    assert_equal "html_format=cid", captured.first.query
    assert_equal "Bearer test-receiving-key", captured.last["Authorization"]
    ENV.delete("RESEND_RECEIVING_API_KEY")
    ENV["RESEND_API_KEY"] = "shared-full-access-test-key"
    SafeHttpClient.stub(:request, ->(_uri, request, **_options) { captured = request; SafeHttpClient::Response.new(code: 200, body: data.to_json, headers: {}) }) do
      assert_equal data, ResendReceivingClient.new.email(data.fetch("id"))
    end
    assert_equal "Bearer shared-full-access-test-key", captured["Authorization"]
    SafeHttpClient.stub(:request, ->(*) { SafeHttpClient::Response.new(code: 403, body: "secret provider response", headers: {}) }) do
      error = assert_raises(ResendReceivingClient::Error) { ResendReceivingClient.new.email(data.fetch("id")) }
      assert_not_includes error.message, "secret provider response"
    end
  end
end
