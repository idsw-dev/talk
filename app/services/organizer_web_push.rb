require "web-push"
require "timeout"

class OrganizerWebPush
  class Error < StandardError; end
  class Expired < Error; end

  def self.public_key
    ENV["VAPID_PUBLIC_KEY"].to_s
  end

  def self.configured?
    return false unless public_key.present? && ENV["VAPID_PRIVATE_KEY"].present? && ENV["VAPID_SUBJECT"].present?
    subject = URI.parse(ENV.fetch("VAPID_SUBJECT"))
    return false unless (subject.is_a?(URI::MailTo) && subject.to.present?) || (subject.is_a?(URI::HTTPS) && subject.host.present?)
    WebPush::VapidKey.from_keys(public_key, ENV.fetch("VAPID_PRIVATE_KEY")).curve.check_key
  rescue URI::InvalidURIError, ArgumentError, OpenSSL::PKey::PKeyError, OpenSSL::PKey::ECError, OpenSSL::PKey::EC::Point::Error
    false
  end

  def self.deliver(subscription, incoming_email)
    raise Error, "VAPID keys are not configured" unless configured?
    raise Expired if subscription.vapid_public_key != public_key

    message = { title: "New organizer email", body: "Open IDSW Talk to read it.", tag: "incoming-email-#{incoming_email.id}",
      path: "/organizer/incoming_emails/#{incoming_email.id}" }.to_json
    request = WebPush::Request.new(message: message, subscription: { endpoint: subscription.endpoint, keys: { p256dh: subscription.p256dh, auth: subscription.auth_key } },
      vapid: { subject: ENV.fetch("VAPID_SUBJECT"), public_key: public_key, private_key: ENV.fetch("VAPID_PRIVATE_KEY") }, ttl: 300)
    uri = URI(subscription.endpoint)
    post = Net::HTTP::Post.new(uri)
    request.headers.each { |name, value| post[name] = value }
    post.body = request.body
    response = Timeout.timeout(30) { SafeHttpClient.request(uri, post, limit: 64.kilobytes) }
    raise Expired if response.code.in?([ 404, 410 ])
    raise Error, "Browser push failed (HTTP #{response.code})" unless response.code.between?(200, 299)
  end
end
