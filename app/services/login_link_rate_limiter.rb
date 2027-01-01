class LoginLinkRateLimiter
  class TooManyRequests < StandardError; end

  EMAIL_LIMIT = 5
  EMAIL_WINDOW = 15.minutes
  IP_LIMIT = 20
  IP_WINDOW = 1.hour

  def self.check!(email:, ip:)
    new(email: email, ip: ip).check!
  end

  def initialize(email:, ip:)
    @email = email.to_s.strip.downcase
    @ip = ip.to_s
  end

  def check!
    if email_limit_reached?
      raise TooManyRequests, "Too many sign-in links requested for this email from this network. Try again after 15 minutes."
    end

    if ip_limit_reached?
      raise TooManyRequests, "Too many sign-in links requested from this network. Try again after 1 hour."
    end

    true
  end

  private

  attr_reader :email, :ip

  def email_limit_reached?
    return false if email.blank? || ip.blank?

    LoginToken.where(email: email, requested_ip: ip)
      .where("created_at >= ?", EMAIL_WINDOW.ago)
      .count >= EMAIL_LIMIT
  end

  def ip_limit_reached?
    return false if ip.blank?

    LoginToken.where(requested_ip: ip)
      .where("created_at >= ?", IP_WINDOW.ago)
      .count >= IP_LIMIT
  end
end
