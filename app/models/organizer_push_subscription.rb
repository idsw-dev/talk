require "base64"
require "openssl"

class OrganizerPushSubscription < ApplicationRecord
  PUSH_HOSTS = %w[fcm.googleapis.com jmt17.google.com updates.push.services.mozilla.com web.push.apple.com].freeze

  belongs_to :conference
  belongs_to :user
  belongs_to :user_session
  has_many :inbox_push_deliveries, dependent: :destroy

  before_validation :set_endpoint_digest
  validates :endpoint, :p256dh, :auth_key, :vapid_public_key, presence: true
  validates :endpoint_digest, uniqueness: { scope: %i[conference_id user_id] }
  validates :endpoint, length: { maximum: 4096 }
  validates :device_name, length: { maximum: 120 }
  validate :valid_endpoint
  validate :valid_keys
  validate :session_belongs_to_user

  def active_for_notifications?
    user_session.elevated? && user.user_roles.where(conference: conference, role: %w[owner organizer]).exists?
  end

  private

  def set_endpoint_digest
    self.endpoint_digest = Digest::SHA256.hexdigest(endpoint.to_s)
  end

  def valid_endpoint
    uri = URI.parse(endpoint.to_s)
    host = uri.host.to_s.downcase
    allowed = PUSH_HOSTS.include?(host) || host.end_with?(".push.apple.com", ".notify.windows.com")
    errors.add(:endpoint, "must be an HTTPS browser push service URL") unless uri.is_a?(URI::HTTPS) && uri.port == 443 && uri.userinfo.nil? && uri.fragment.nil? && allowed
  rescue URI::InvalidURIError
    errors.add(:endpoint, "is invalid")
  end

  def valid_keys
    raise ArgumentError if p256dh.to_s.length > 100 || auth_key.to_s.length > 32
    key = Base64.urlsafe_decode64(p256dh.to_s)
    auth = Base64.urlsafe_decode64(auth_key.to_s)
    raise ArgumentError unless key.bytesize == 65 && key.getbyte(0) == 4 && auth.bytesize == 16

    OpenSSL::PKey::EC::Point.new(OpenSSL::PKey::EC::Group.new("prime256v1"), OpenSSL::BN.new(key, 2))
  rescue ArgumentError, OpenSSL::OpenSSLError
    errors.add(:base, "The browser push keys are invalid")
  end

  def session_belongs_to_user
    errors.add(:user_session, "must belong to this organizer") if user_session && user_session.user_id != user_id
  end
end
