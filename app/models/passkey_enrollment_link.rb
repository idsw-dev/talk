class PasskeyEnrollmentLink < ApplicationRecord
  PURPOSES = %w[bootstrap recovery].freeze
  TTL = 30.minutes

  belongs_to :user
  belongs_to :privileged_invitation, optional: true

  validates :purpose, inclusion: { in: PURPOSES }
  validates :token_digest, :expires_at, presence: true

  scope :usable, -> { where(used_at: nil).where("expires_at > ?", Time.current) }

  def self.issue!(user:, purpose: "bootstrap", privileged_invitation: nil)
    raw_token = SecureRandom.urlsafe_base64(32)
    link = create!(
      user: user,
      purpose: purpose,
      token_digest: digest(raw_token),
      expires_at: TTL.from_now,
      privileged_invitation: privileged_invitation
    )
    AuditLog.record(action: "passkey.enrollment_link.issued", target: link, metadata: { purpose: purpose, user_id: user.id })
    [ raw_token, link ]
  end

  def self.find_usable(raw_token)
    usable.find_by(token_digest: digest(raw_token))
  end

  def consume!
    with_lock do
      raise PasskeyAuthentication::EnrollmentUnavailable if used_at.present? || expires_at.past?

      update!(used_at: Time.current)
    end
  end

  def self.digest(raw_token)
    Digest::SHA256.hexdigest(raw_token.to_s)
  end
end
