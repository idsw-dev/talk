class PrivilegedInvitation < ApplicationRecord
  ROLES = %w[organizer program_lead].freeze
  TTL = 24.hours

  belongs_to :conference
  belongs_to :invited_by, class_name: "User"
  belongs_to :user, optional: true
  has_one :passkey_enrollment_link, dependent: :nullify

  normalizes :email, with: ->(email) { email.to_s.strip.downcase }

  validates :email, format: { with: URI::MailTo::EMAIL_REGEXP }
  validates :role, inclusion: { in: ROLES }
  validates :token_digest, :expires_at, presence: true

  scope :usable, -> { where(accepted_at: nil, revoked_at: nil).where("expires_at > ?", Time.current) }

  def self.issue!(conference:, invited_by:, email:, role:)
    transaction do
      where(conference: conference, email: email.to_s.strip.downcase, role: role, accepted_at: nil, revoked_at: nil).update_all(revoked_at: Time.current, updated_at: Time.current)
      raw_token = SecureRandom.urlsafe_base64(32)
      invitation = create!(conference: conference, invited_by: invited_by, email: email, role: role, token_digest: digest(raw_token), expires_at: TTL.from_now)
      [ raw_token, invitation ]
    end
  end

  def self.find_usable(raw_token)
    usable.find_by(token_digest: digest(raw_token))
  end

  def accept!(accepting_user)
    with_lock do
      raise ActiveRecord::RecordInvalid, self unless accepting_user.email == email && accepted_at.nil? && revoked_at.nil? && expires_at.future?
      update!(user: accepting_user, accepted_at: Time.current)
    end
  end

  def activate_role!
    raise ActiveRecord::RecordInvalid, self unless accepted_at? && user
    user.ensure_role!(role, conference)
  end

  def self.digest(raw_token)
    Digest::SHA256.hexdigest(raw_token.to_s)
  end
end
