require "test_helper"
require_relative "../support/inbox_test_support"

class OrganizerInboxTest < ActionDispatch::IntegrationTest
  include InboxTestSupport
  include ActiveJob::TestHelper

  setup do
    setup_inbox_environment
    @conference = make_inbox_conference
    @organizer = sign_in_inbox_organizer(@conference)
  end

  teardown { restore_inbox_environment }

  test "signed received events are queued once and contain no imported body yet" do
    data = inbox_data
    payload, headers = signed_webhook(data)
    assert_difference "IncomingEmail.count", 1 do
      post "/webhooks/resend", params: payload, headers: headers
      assert_response :success
    end
    email = IncomingEmail.last
    assert_equal @conference, email.conference
    assert_equal data.fetch("id"), email.provider_email_id
    assert_equal "pending", email.status
    assert_nil email.text_body
    assert_enqueued_with(job: ImportIncomingEmailJob, args: [ email.id ])
    assert_no_difference "IncomingEmail.count" do
      post "/webhooks/resend", params: payload, headers: headers
      assert_response :success
      payload, headers = signed_webhook(data, id: "msg_another_attempt")
      post "/webhooks/resend", params: payload, headers: headers
      assert_response :success
    end
  end

  test "missing invalid old and future signatures cannot create email" do
    data = inbox_data
    payload, headers = signed_webhook(data)
    [ {}, headers.merge("svix-signature" => "v1,wrong"), headers.merge("svix-timestamp" => "bad") ].each do |invalid|
      assert_no_difference "IncomingEmail.count" do
        post "/webhooks/resend", params: payload, headers: invalid.merge("CONTENT_TYPE" => "application/json")
        assert_response :unauthorized
      end
    end
    [ 10.minutes.ago.to_i, 10.minutes.from_now.to_i ].each do |timestamp|
      payload, headers = signed_webhook(data, timestamp: timestamp)
      post "/webhooks/resend", params: payload, headers: headers
      assert_response :unauthorized
    end
    payload, headers = signed_webhook(data)
    post "/webhooks/resend", params: payload.sub("Speaker arrival", "Altered"), headers: headers
    assert_response :unauthorized
  end

  test "webhook fails closed without configuration and rejects oversized or invalid input" do
    payload, headers = signed_webhook(inbox_data)
    ENV.delete("RESEND_WEBHOOK_SECRET")
    post "/webhooks/resend", params: payload, headers: headers
    assert_response :service_unavailable
    ENV["RESEND_WEBHOOK_SECRET"] = "whsec_#{Base64.strict_encode64('test secret')}"
    post "/webhooks/resend", params: "x" * (1.megabyte + 1), headers: headers
    assert_response :content_too_large
    payload, headers = signed_webhook(inbox_data, raw: '{"type":"email.received","data":{}}')
    post "/webhooks/resend", params: payload, headers: headers
    assert_response :bad_request
    [ "null", "[]", '{"type":"email.received","data":null}' ].each do |raw|
      payload, headers = signed_webhook(inbox_data, raw: raw)
      post "/webhooks/resend", params: payload, headers: headers
      assert_response :bad_request
    end
    assert_equal 0, IncomingEmail.count
  end

  test "routing uses the envelope recipient and ignores other mail and event types" do
    data = inbox_data.merge("received_for" => [ "different@example.com" ])
    payload, headers = signed_webhook(data)
    post "/webhooks/resend", params: payload, headers: headers
    assert_response :success
    assert_equal 0, IncomingEmail.count
    payload, headers = signed_webhook(inbox_data, type: "email.sent")
    post "/webhooks/resend", params: payload, headers: headers
    assert_response :success
    assert_equal 0, IncomingEmail.count
    payload, headers = signed_webhook(inbox_data(to: "alias@example.com").merge("received_for" => [ "cfp@example.com" ]))
    post "/webhooks/resend", params: payload, headers: headers
    assert_response :success
    assert_equal 1, IncomingEmail.count
  end

  test "inbox reader search and personal read state stay inside the conference" do
    email = incoming_email(@conference)
    email.update!(status: "imported", imported_at: Time.current, text_body: "Private arrival details", html_body: "<script>alert(1)</script><img src='https://tracker.example.com/pixel'><p>Hello <strong>speaker</strong></p><a href='javascript:alert(1)'>bad</a>")
    other = Conference.create!(name: "Other", slug: "other-inbox", timezone: "Asia/Jakarta", inbound_email_address: "other@example.com")
    foreign = incoming_email(other, to: "other@example.com", subject: "Private other conference")
    get organizer_incoming_emails_path
    assert_response :success
    assert_select ".inbox-message-link strong", text: email.display_subject
    assert_no_match /Private other conference/, response.body
    get organizer_incoming_email_path(email)
    assert_response :success
    assert_equal "no-store", response.headers["Cache-Control"]
    assert_select "meta[name='turbo-cache-control'][content='no-cache']"
    assert_select ".inbox-reader script, .inbox-reader img, .inbox-reader a[href^='javascript:']", count: 0
    assert_select ".inbox-reader strong", "speaker"
    assert_select ".inbox-reader", text: /alert\(1\)/, count: 0
    assert_not email.read_by?(@organizer), "GET must not change read status"
    post read_organizer_incoming_email_path(email)
    assert email.read_by?(@organizer)
    second = User.create!(email: "second-organizer@example.com")
    assert_not email.read_by?(second)
    get organizer_incoming_emails_path, params: { unread: "1" }
    assert_select ".inbox-message-link", count: 0
    post unread_organizer_incoming_email_path(email)
    assert_not email.read_by?(@organizer)
    get organizer_incoming_emails_path, params: { q: "arrival" }
    assert_select ".inbox-message-link", count: 1
    get organizer_incoming_emails_path, params: { q: "%" }
    assert_select ".inbox-message-link", count: 0
    get organizer_incoming_email_path(foreign)
    assert_response :not_found
    post read_organizer_incoming_email_path(foreign)
    assert_response :not_found
    assert_not foreign.read_by?(@organizer)
  end

  test "sender and subject searches match literal SQL wildcard characters" do
    email = incoming_email(@conference, subject: "100% confirmed_under\\travel")
    [ "100%", "confirmed_", "\\travel" ].each do |query|
      get organizer_incoming_emails_path, params: { q: query }
      assert_select ".inbox-message-link strong", text: email.display_subject
    end
    get organizer_incoming_emails_path, params: { q: "missing_" }
    assert_select ".inbox-message-link", count: 0
  end

  test "attachments require organizer access and cannot cross message boundaries" do
    email = incoming_email(@conference)
    email.attachments.attach(io: StringIO.new("<script>unsafe if displayed</script>"), filename: "slides.html", content_type: "text/html")
    file = email.attachments.first
    get download_organizer_incoming_email_path(email, attachment_id: file.id)
    assert_response :success
    assert_equal "application/octet-stream", response.media_type
    assert_match /attachment/, response.headers["Content-Disposition"]
    another = incoming_email(@conference)
    get download_organizer_incoming_email_path(another, attachment_id: file.id)
    assert_response :not_found
    delete session_path
    get download_organizer_incoming_email_path(email, attachment_id: file.id)
    assert_response :redirect
  end

  test "receiving configuration is normalized unique and organizer protected" do
    patch organizer_inbox_settings_path, params: { conference: { inbound_email_address: " NEW@example.com " } }
    assert_redirected_to edit_organizer_inbox_settings_path
    assert_equal "new@example.com", @conference.reload.inbound_email_address
    post organizer_inbox_sync_path
    assert_match /API access/, flash[:alert]
    ENV["RESEND_RECEIVING_API_KEY"] = "test-key"
    assert_enqueued_with(job: SyncInboxJob, args: [ @conference.id, { backfill: true } ]) { post organizer_inbox_sync_path }
    patch organizer_inbox_settings_path, params: { conference: { inbound_email_address: "" } }
    assert_nil @conference.reload.inbound_email_address
    delete session_path
    get organizer_incoming_emails_path
    assert_response :redirect
    get edit_organizer_inbox_settings_path
    assert_response :redirect
    assert_no_difference "IncomingEmail.count" do
      post organizer_inbox_sync_path
      assert_response :redirect
    end
  end

  test "push registration requires VAPID keys organizer access and owner scoped deletion" do
    configure_test_vapid
    attributes = push_attributes
    post organizer_push_subscriptions_path, params: { subscription: attributes }, as: :json
    assert_response :created
    subscription = OrganizerPushSubscription.last
    assert_equal @organizer, subscription.user
    assert_equal UserSession.last, subscription.user_session
    get organizer_push_subscriptions_path, as: :json
    assert_response :success
    assert_equal "no-store", response.headers["Cache-Control"]
    assert_equal subscription.id, response.parsed_body.fetch("subscriptions").first.fetch("id")
    assert_no_difference "OrganizerPushSubscription.count" do
      post organizer_push_subscriptions_path, params: { subscription: attributes }, as: :json
      assert_response :created
    end
    post organizer_push_subscriptions_path, params: { subscription: attributes.merge(vapid_public_key: "stale") }, as: :json
    assert_response :conflict
    post organizer_push_subscriptions_path, params: { subscription: attributes.merge(endpoint: "https://127.0.0.1/private") }, as: :json
    assert_response :unprocessable_entity
    foreign = push_subscription(@conference)
    delete organizer_push_subscription_path(foreign), as: :json
    assert_response :not_found
    delete organizer_push_subscription_path(subscription), as: :json
    assert_response :no_content
    ENV.delete("VAPID_PRIVATE_KEY")
    post organizer_push_subscriptions_path, params: { subscription: attributes }, as: :json
    assert_response :service_unavailable
    delete session_path
    get organizer_push_subscriptions_path, as: :json
    assert_response :redirect
  end

  test "a reviewer cannot read email or enable notifications" do
    User.create!(email: "remaining-organizer@example.com").ensure_role!(:organizer, @conference)
    @organizer.user_roles.where(role: "organizer").destroy_all
    @organizer.ensure_role!(:reviewer, @conference)
    get organizer_incoming_emails_path
    assert_redirected_to root_path
    post organizer_push_subscriptions_path, params: { subscription: push_attributes }, as: :json
    assert_redirected_to root_path
  end

  test "browser mutations require CSRF while signed webhooks do not" do
    previous = ActionController::Base.allow_forgery_protection
    ActionController::Base.allow_forgery_protection = true
    configure_test_vapid
    assert_no_difference "OrganizerPushSubscription.count" do
      post organizer_push_subscriptions_path, params: { subscription: push_attributes }, as: :json
      assert_response :unprocessable_entity
    end
    assert_no_changes -> { @conference.reload.inbound_email_address } do
      patch organizer_inbox_settings_path, params: { conference: { inbound_email_address: "forged@example.com" } }
      assert_response :unprocessable_entity
    end
    payload, headers = signed_webhook(inbox_data)
    assert_difference "IncomingEmail.count", 1 do
      post "/webhooks/resend", params: payload, headers: headers
      assert_response :success
    end
  ensure
    ActionController::Base.allow_forgery_protection = previous
  end

  test "PWA provides push handlers without caching private pages" do
    get pwa_manifest_path(format: :json)
    assert_response :success
    assert_equal "standalone", response.parsed_body.fetch("display")
    get pwa_service_worker_path
    assert_response :success
    assert_includes response.body, 'addEventListener("push"'
    assert_includes response.body, 'cache.match("/offline.html")'
    assert_includes response.body, "PUBLIC_FILES.includes(url.pathname)"
    assert_not_includes response.body, "VAPID_PRIVATE_KEY"
  end
end
