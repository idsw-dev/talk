class LoginToken < ApplicationRecord
  TOKEN_TTL = -> { ENV.fetch("LOGIN_LINK_TTL_MINUTES", 30).to_i.minutes }

  belongs_to :user, optional: true

  normalizes :email, with: ->(email) { email.to_s.strip.downcase }

  validates :email, presence: true, format: { with: URI::MailTo::EMAIL_REGEXP }
  validates :token_digest, :purpose, :expires_at, presence: true

  scope :usable, -> { where(used_at: nil).where("expires_at > ?", Time.current) }
  scope :expired_or_used, -> { where("used_at IS NOT NULL OR expires_at <= ?", Time.current) }

  def self.issue!(email:, ip:, user_agent:)
    raw_token = SecureRandom.urlsafe_base64(32)
    user = User.find_or_create_by!(email: email.to_s.strip.downcase)

    login_token = create!(
      user: user,
      email: user.email,
      token_digest: digest(raw_token),
      expires_at: TOKEN_TTL.call.from_now,
      requested_ip: ip,
      requested_user_agent: user_agent
    )

    [ raw_token, login_token ]
  end

  def self.consume(raw_token)
    token = usable.find_by(token_digest: digest(raw_token))
    return nil unless token

    token.update!(used_at: Time.current)
    token.user || User.find_or_create_by!(email: token.email)
  end

  def self.digest(raw_token)
    Digest::SHA256.hexdigest(raw_token.to_s)
  end

  def self.prune_expired_and_used!(older_than: 7.days.ago)
    expired_or_used.where("updated_at <= ?", older_than).delete_all
  end
end
