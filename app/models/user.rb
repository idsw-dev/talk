class User < ApplicationRecord
  has_many :inbox_replies, dependent: :nullify
  has_many :incoming_email_reads, dependent: :destroy
  has_many :organizer_push_subscriptions, dependent: :destroy
  has_many :user_roles, dependent: :destroy
  has_many :conferences, through: :user_roles
  has_many :user_sessions, dependent: :destroy
  has_many :passkey_credentials, dependent: :destroy
  has_many :passkey_ceremonies, dependent: :destroy
  has_many :passkey_enrollment_links, dependent: :destroy
  has_many :privileged_invitations, dependent: :nullify
  has_one :speaker_profile, dependent: :destroy
  has_many :reviewer_assignments, foreign_key: :reviewer_id, dependent: :destroy
  has_many :proposal_review_comments, foreign_key: :author_id, dependent: :destroy
  has_many :api_keys, dependent: :destroy

  normalizes :email, with: ->(email) { email.to_s.strip.downcase }

  validates :email, presence: true, uniqueness: true, format: { with: URI::MailTo::EMAIL_REGEXP }

  def role?(role, conference)
    user_roles.exists?(role: role.to_s, conference: conference)
  end

  def ensure_role!(role, conference)
    user_roles.find_or_create_by!(role: role.to_s, conference: conference)
  end

  def ensure_speaker_profile!
    speaker_profile || create_speaker_profile!(name: email.to_s.split("@").first.presence || "Speaker")
  end

  def ensure_webauthn_user_handle!
    return webauthn_user_handle if webauthn_user_handle.present?

    update!(webauthn_user_handle: WebAuthn.generate_user_id)
    webauthn_user_handle
  end
end
