class ApiKey < ApplicationRecord
  ACCESS_LEVELS = %w[reviewer organizer].freeze
  LIFETIME = 6.months
  TOKEN_PREFIX = "idsw_"

  belongs_to :user
  belongs_to :conference

  validates :name, presence: true, length: { maximum: 80 }
  validates :access_level, inclusion: { in: ACCESS_LEVELS }
  validates :token_digest, presence: true, uniqueness: true
  validates :token_prefix, presence: true
  validates :expires_at, presence: true

  scope :active, -> { where(revoked_at: nil).where("expires_at > ?", Time.current) }

  def self.issue!(user:, conference:, access_level:, name:)
    raw_token = "#{TOKEN_PREFIX}#{SecureRandom.urlsafe_base64(32)}"
    api_key = create!(
      user: user,
      conference: conference,
      access_level: access_level,
      name: name,
      token_digest: digest(raw_token),
      token_prefix: raw_token.first(13),
      expires_at: LIFETIME.from_now
    )
    [ raw_token, api_key ]
  end

  def self.authenticate(raw_token)
    return if raw_token.blank?

    active.find_by(token_digest: digest(raw_token))
  end

  def self.digest(raw_token)
    OpenSSL::Digest::SHA256.hexdigest(raw_token)
  end

  def active?
    revoked_at.blank? && expires_at.future?
  end

  def revoke!
    update!(revoked_at: Time.current)
  end

  def touch_last_used!
    update_column(:last_used_at, Time.current)
  end
end
