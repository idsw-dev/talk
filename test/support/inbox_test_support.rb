require "web-push"
require "minitest/mock"

module InboxTestSupport
  ENV_KEYS = %w[RESEND_WEBHOOK_SECRET RESEND_RECEIVING_API_KEY RESEND_API_KEY VAPID_PUBLIC_KEY VAPID_PRIVATE_KEY VAPID_SUBJECT].freeze

  def setup_inbox_environment
    @saved_inbox_env = ENV_KEYS.to_h { |key| [ key, ENV[key] ] }
    ENV_KEYS.each { |key| ENV.delete(key) }
    ENV["RESEND_WEBHOOK_SECRET"] = "whsec_#{Base64.strict_encode64('test signing secret for webhook') }"
  end

  def restore_inbox_environment
    @saved_inbox_env&.each { |key, value| value.nil? ? ENV.delete(key) : ENV[key] = value }
  end

  def configure_test_vapid
    key = WebPush.generate_key
    ENV["VAPID_PUBLIC_KEY"] = key.public_key
    ENV["VAPID_PRIVATE_KEY"] = key.private_key
    ENV["VAPID_SUBJECT"] = "mailto:organizer@example.com"
  end

  def make_inbox_conference
    Conference.destroy_all
    Conference.create!(name: "Inbox test", slug: "inbox-test", timezone: "Asia/Jakarta", inbound_email_address: "cfp@example.com")
  end

  def inbox_data(id: SecureRandom.uuid, to: "cfp@example.com", subject: "Speaker arrival")
    { "id" => id, "from" => "Speaker <speaker@example.com>", "to" => [ to ], "subject" => subject,
      "created_at" => Time.current.iso8601(6), "message_id" => "<#{id}@example.com>", "text" => "Hello organizers", "html" => "<p><strong>Hello</strong> organizers</p>", "headers" => { "in-reply-to" => "<sent-#{id}@example.com>" } }
  end

  def incoming_email(conference, notify: true, **attributes)
    IncomingEmailIngestion.receive!(inbox_data(**attributes), conference: conference, notify: notify)
  end

  def sign_in_inbox_organizer(conference)
    user = User.create!(email: "inbox-organizer@example.com")
    user.ensure_role!(:organizer, conference)
    token, = LoginToken.issue!(email: user.email, ip: "127.0.0.1", user_agent: "Inbox test")
    get magic_link_path(token)
    follow_redirect!
    UserSession.last.elevate!
    user
  end

  def push_attributes(endpoint: "https://fcm.googleapis.com/fcm/send/test")
    key = WebPush.generate_key
    { endpoint: endpoint, p256dh: key.public_key, auth_key: Base64.urlsafe_encode64("a" * 16), vapid_public_key: OrganizerWebPush.public_key }
  end

  def push_subscription(conference, user: nil, user_session: nil)
    user ||= User.create!(email: "push-organizer@example.com")
    user.ensure_role!(:organizer, conference)
    user_session ||= UserSession.start!(user: user, ip_address: "127.0.0.1", user_agent: "Push test")
    user_session.elevate!
    conference.organizer_push_subscriptions.create!(push_attributes.merge(user: user, user_session: user_session))
  end

  def signed_webhook(data, timestamp: Time.current.to_i, id: "msg_test", type: "email.received", raw: nil)
    payload = raw || { type: type, data: data.except("id").merge("email_id" => data.fetch("id")) }.to_json
    key = Base64.strict_decode64(ENV.fetch("RESEND_WEBHOOK_SECRET").delete_prefix("whsec_"))
    signature = Base64.strict_encode64(OpenSSL::HMAC.digest("SHA256", key, "#{id}.#{timestamp}.#{payload}"))
    [ payload, { "CONTENT_TYPE" => "application/json", "svix-id" => id, "svix-timestamp" => timestamp.to_s, "svix-signature" => "v1,#{signature}" } ]
  end

  class ReceivingClient
    attr_accessor :data, :files, :fail_url, :pages
    attr_reader :downloads, :requests

    def initialize(data, files: [])
      @data, @files, @downloads, @requests = data, files, Hash.new(0), []
    end

    def email(id)
      @requests << id
      @data
    end

    def attachments(_id)
      @files
    end

    def download(url)
      @downloads[url] += 1
      raise ResendReceivingClient::Error, "Controlled failure" if url == @fail_url
      "fake attachment bytes"
    end

    def list(after:)
      @requests << after
      @pages.fetch(after)
    end
  end
end
