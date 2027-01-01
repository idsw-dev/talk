require "base64"
require "openssl"

class ResendWebhookVerifier
  class InvalidSignature < StandardError; end

  def self.verify!(body:, headers:)
    secret = ENV["RESEND_WEBHOOK_SECRET"].to_s
    raise InvalidSignature if secret.blank?

    id = headers["svix-id"].to_s
    timestamp = headers["svix-timestamp"].to_s
    raise InvalidSignature unless id.present? && timestamp.match?(/\A\d+\z/) && (Time.current.to_i - timestamp.to_i).abs <= 300

    key = Base64.strict_decode64(secret.delete_prefix("whsec_"))
    raise InvalidSignature if key.empty?

    expected = Base64.strict_encode64(OpenSSL::HMAC.digest("SHA256", key, "#{id}.#{timestamp}.#{body}"))
    valid = headers["svix-signature"].to_s.split.any? do |signature|
      version, value = signature.split(",", 2)
      version == "v1" && value && ActiveSupport::SecurityUtils.secure_compare(expected, value)
    end
    raise InvalidSignature unless valid
  rescue ArgumentError
    raise InvalidSignature
  end
end
