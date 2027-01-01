require "test_helper"

class EmailDeliveryServiceTest < ActiveSupport::TestCase
  self.use_transactional_tests = false
  setup do
    @conference = Conference.create!(
      name: "Email Test",
      slug: "email-test",
      timezone: "Asia/Jakarta",
      contact_email: "organizer@example.com"
    )
    @conference.email_templates.create!(
      template_key: "login_link",
      subject: "Sign in",
      body: "Open %{login_url}"
    )
  end

  teardown do
    delivery_ids = @conference.email_deliveries.ids
    @conference.destroy!
    EmailDelivery.where(id: delivery_ids).destroy_all
  end

  test "sends real email through Resend" do
    response = Net::HTTPOK.new("1.1", "200", "OK")
    response.instance_variable_set(:@read, true)
    response.instance_variable_set(:@body, '{"id":"resend-message-id"}')
    captured_request = nil
    service = build_service
    service.define_singleton_method(:perform_request) do |request, _uri|
      captured_request = request
      response
    end

    with_env(
      "EMAIL_DELIVERY_MODE" => "real",
      "EMAIL_PROVIDER" => "resend",
      "RESEND_API_KEY" => "test-key",
      "DEFAULT_FROM_EMAIL" => "IDSW CFP <cfp@cfp.idsw.dev>"
    ) do
      delivery = service.deliver!

      assert_equal "sent", delivery.status
      assert_equal "resend", delivery.provider
      assert_equal "resend-message-id", delivery.provider_message_id
      assert_equal "Bearer test-key", captured_request["Authorization"]
      assert_equal "application/json", captured_request["Content-Type"]
      assert_equal "email-delivery/#{delivery.id}", captured_request["Idempotency-Key"]
      assert_equal({
        "from" => "IDSW CFP <cfp@cfp.idsw.dev>",
        "to" => [ "speaker@example.com" ],
        "subject" => "Sign in",
        "text" => "Open https://cfp.idsw.dev/magic_links/token"
      }, JSON.parse(captured_request.body))
    end
  end

  test "records a Resend API failure" do
    response = Net::HTTPBadRequest.new("1.1", "400", "Bad Request")
    response.instance_variable_set(:@read, true)
    response.instance_variable_set(:@body, '{"message":"Invalid from address"}')
    service = build_service
    service.define_singleton_method(:perform_request) { |_request, _uri| response }

    with_env("EMAIL_DELIVERY_MODE" => "real", "EMAIL_PROVIDER" => "resend", "RESEND_API_KEY" => "test-key") do
      delivery = service.deliver!

      assert delivery.failed?
      assert_includes delivery.error_message, "Resend returned 400"
    end
  end

  test "uses one provider idempotency key across retry attempts" do
    root = EmailDelivery.create!(conference: @conference, template_key: "login_link", recipient_email: "speaker@example.com", subject: "Sign in", body_snapshot: "Open link", delivery_mode: "real", status: "failed", failed_at: Time.current, error_message: "Controlled failure")
    response = Net::HTTPOK.new("1.1", "200", "OK")
    response.instance_variable_set(:@read, true)
    response.instance_variable_set(:@body, '{"id":"resend-retry-id"}')
    captured_request = nil
    service = EmailDeliveryService.new(conference: @conference, template_key: "login_link", recipient_email: "speaker@example.com", variables: { login_url: "https://cfp.idsw.dev/magic_links/token" }, deliverable: nil, retry_of: root)
    service.define_singleton_method(:perform_request) do |request, _uri|
      captured_request = request
      response
    end

    with_env("EMAIL_DELIVERY_MODE" => "real", "EMAIL_PROVIDER" => "resend", "RESEND_API_KEY" => "test-key") do
      service.deliver!
    end

    assert_equal "email-delivery/#{root.id}", captured_request["Idempotency-Key"]
  end

  test "speaker communication sends both html and text snapshots through the provider" do
    delivery = EmailDelivery.create!(conference: @conference, template_key: "speaker_communication", recipient_email: "speaker@example.com", subject: "Travel", body_snapshot: "**Welcome**", delivery_mode: "real", provider: "resend", metadata_json: { "html_body" => "<p><strong>Welcome</strong></p>", "reply_to" => "saved-inbox@example.com" })
    response = Net::HTTPOK.new("1.1", "200", "OK")
    response.instance_variable_set(:@read, true)
    response.instance_variable_set(:@body, '{"id":"html-message"}')
    service = build_service
    captured = nil
    service.define_singleton_method(:perform_request) do |request, _uri|
      captured = JSON.parse(request.body)
      response
    end
    with_env("RESEND_API_KEY" => "test-key") { service.perform!(delivery) }
    assert_equal "**Welcome**", captured.fetch("text")
    assert_equal "<p><strong>Welcome</strong></p>", captured.fetch("html")
    assert_equal "saved-inbox@example.com", captured.fetch("reply_to")
    assert_equal "sent", delivery.reload.status
  end

  test "inbox reply sends reviewed threading headers to Resend" do
    headers = { "In-Reply-To" => "<parent@example.com>", "References" => "<root@example.com> <parent@example.com>", "Message-ID" => "<reply@example.com>" }
    delivery = EmailDelivery.create!(conference: @conference, template_key: "inbox_reply", recipient_email: "speaker@example.com", subject: "Re: Dinner", body_snapshot: "Yes\n\n> Original", delivery_mode: "real", provider: "resend", metadata_json: { "headers" => headers, "reply_to" => "cfp@example.com", "html_body" => "<p>Yes</p><blockquote>Original</blockquote>" })
    response = Net::HTTPOK.new("1.1", "200", "OK")
    response.instance_variable_set(:@read, true)
    response.instance_variable_set(:@body, '{"id":"reply-provider-id"}')
    service = build_service
    captured = nil
    service.define_singleton_method(:perform_request) do |request, _uri|
      captured = JSON.parse(request.body)
      response
    end
    with_env("RESEND_API_KEY" => "test-key") { service.perform!(delivery) }
    assert_equal headers, captured.fetch("headers")
    assert_equal "cfp@example.com", captured.fetch("reply_to")
    assert_equal "Yes\n\n> Original", captured.fetch("text")
    assert_equal "sent", delivery.reload.status
  end

  private

  def build_service
    EmailDeliveryService.new(
      conference: @conference,
      template_key: "login_link",
      recipient_email: "speaker@example.com",
      variables: { login_url: "https://cfp.idsw.dev/magic_links/token" },
      deliverable: nil,
      retry_of: nil
    )
  end

  def with_env(values)
    original = values.to_h { |key, _value| [ key, ENV[key] ] }
    values.each { |key, value| ENV[key] = value }
    yield
  ensure
    original.each { |key, value| ENV[key] = value }
  end
end
