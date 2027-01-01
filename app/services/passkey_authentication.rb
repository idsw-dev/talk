class PasskeyAuthentication
  class Error < StandardError; end
  class EnrollmentUnavailable < Error; end
  class CeremonyUnavailable < Error; end
  class CredentialUnavailable < Error; end

  ELEVATION_OPERATION = "elevation"

  def self.registration_options!(enrollment_link:, user_session:)
    new(user: enrollment_link.user, user_session: user_session).registration_options!(enrollment_link: enrollment_link)
  end

  def self.register!(enrollment_link:, user_session:, credential_params:, name:)
    new(user: enrollment_link.user, user_session: user_session).register!(
      enrollment_link: enrollment_link,
      credential_params: credential_params,
      name: name
    )
  end

  def self.assertion_options!(user:, user_session:, operation: ELEVATION_OPERATION)
    new(user: user, user_session: user_session).assertion_options!(operation: operation)
  end

  def self.verify_assertion!(user:, user_session:, operation:, credential_params:)
    new(user: user, user_session: user_session).verify_assertion!(operation: operation, credential_params: credential_params)
  end

  def initialize(user:, user_session:)
    @user = user
    @user_session = user_session
  end

  def registration_options!(enrollment_link:)
    validate_enrollment!(enrollment_link)
    options = WebAuthn::Credential.options_for_create(
      user: { id: user.ensure_webauthn_user_handle!, name: user.email, display_name: user.email },
      exclude: user.passkey_credentials.pluck(:webauthn_id),
      attestation: "none",
      authenticator_selection: {
        resident_key: "preferred",
        user_verification: "required"
      }
    )
    create_ceremony!(operation: registration_operation(enrollment_link), challenge: options.challenge)
    options
  end

  def register!(enrollment_link:, credential_params:, name:)
    validate_enrollment!(enrollment_link)
    ceremony = consume_ceremony!(registration_operation(enrollment_link))
    credential = WebAuthn::Credential.from_create(credential_params)
    credential.verify(ceremony.challenge, user_verification: true)

    passkey = enrollment_link.with_lock do
      raise EnrollmentUnavailable if enrollment_link.used_at.present? || enrollment_link.expires_at.past?

      created_passkey = user.passkey_credentials.create!(
        name: name,
        webauthn_id: credential.id,
        public_key: credential.public_key,
        sign_count: credential.sign_count,
        transports_json: Array(credential_params.dig("response", "transports"))
      )
      enrollment_link.update!(used_at: Time.current)
      enrollment_link.privileged_invitation&.activate_role!
      user_session.elevate!
      created_passkey
    end
    passkey
  rescue WebAuthn::Error => error
    raise Error, error.message
  end

  def assertion_options!(operation:)
    ensure_active_session!
    raise CredentialUnavailable if user.passkey_credentials.none?

    options = WebAuthn::Credential.options_for_get(
      allow: user.passkey_credentials.pluck(:webauthn_id),
      user_verification: "required"
    )
    create_ceremony!(operation: operation, challenge: options.challenge)
    options
  end

  def verify_assertion!(operation:, credential_params:)
    ensure_active_session!
    ceremony = consume_ceremony!(operation)
    credential = WebAuthn::Credential.from_get(credential_params)
    passkey = user.passkey_credentials.find_by!(webauthn_id: credential.id)
    credential.verify(
      ceremony.challenge,
      public_key: passkey.public_key,
      sign_count: passkey.sign_count,
      user_verification: true
    )
    passkey.update!(sign_count: credential.sign_count, last_used_at: Time.current)
    operation == ELEVATION_OPERATION ? user_session.elevate! : user_session.step_up!(operation)
    passkey
  rescue ActiveRecord::RecordNotFound
    raise CredentialUnavailable
  rescue WebAuthn::Error => error
    raise Error, error.message
  end

  private

  attr_reader :user, :user_session

  def validate_enrollment!(enrollment_link)
    ensure_active_session!
    raise EnrollmentUnavailable unless enrollment_link.user_id == user.id && enrollment_link.used_at.nil? && enrollment_link.expires_at.future?
  end

  def ensure_active_session!
    raise CeremonyUnavailable unless user_session&.active? && user_session.user_id == user.id
  end

  def registration_operation(enrollment_link)
    "registration:#{enrollment_link.id}"
  end

  def create_ceremony!(operation:, challenge:)
    PasskeyCeremony.usable.where(user: user, user_session: user_session, operation: operation).update_all(consumed_at: Time.current, updated_at: Time.current)
    PasskeyCeremony.create!(
      user: user,
      user_session: user_session,
      operation: operation,
      challenge: challenge,
      expires_at: PasskeyCeremony::TTL.from_now
    )
  end

  def consume_ceremony!(operation)
    ceremony = PasskeyCeremony.usable.where(user: user, user_session: user_session, operation: operation).order(created_at: :desc).first
    raise CeremonyUnavailable unless ceremony

    ceremony.consume!
    ceremony
  end
end
