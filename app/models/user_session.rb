class UserSession < ApplicationRecord
  self.table_name = "sessions"

  belongs_to :user
  has_many :organizer_push_subscriptions, dependent: :destroy
  has_many :passkey_ceremonies, dependent: :delete_all

  validates :session_id, presence: true, uniqueness: true

  scope :active, -> { where(revoked_at: nil).where("expires_at IS NULL OR expires_at > ?", Time.current) }
  scope :expired_or_revoked, -> { where("revoked_at IS NOT NULL OR expires_at <= ?", Time.current) }

  def self.start!(user:, ip_address:, user_agent:)
    create!(
      user: user,
      session_id: SecureRandom.urlsafe_base64(32),
      data: "{}",
      expires_at: 30.days.from_now,
      last_seen_at: Time.current,
      ip_address: ip_address,
      user_agent: user_agent
    )
  end

  def active?
    revoked_at.blank? && (expires_at.blank? || expires_at.future?)
  end

  def touch_seen!
    update_column(:last_seen_at, Time.current)
  end

  def revoke!
    update!(revoked_at: Time.current)
  end

  def elevated?
    active? && privileged_elevated_at.present?
  end

  def elevate!
    update!(privileged_elevated_at: Time.current)
  end

  def step_up!(operation)
    update!(step_up_operation: operation, step_up_verified_at: Time.current)
  end

  def fresh_step_up?(operation, at: Time.current)
    active? && step_up_operation == operation.to_s && step_up_verified_at.present? && step_up_verified_at >= PasskeyCeremony::TTL.ago(at)
  end

  def self.prune_expired_and_revoked!(older_than: 30.days.ago)
    expired_or_revoked.where("updated_at <= ?", older_than).delete_all
  end
end
