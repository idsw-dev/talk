require "test_helper"

class PrivilegedAuthenticationTest < ActiveSupport::TestCase
  FakeOptions = Data.define(:challenge) do
    def as_json(*)
      { "challenge" => challenge }
    end
  end

  class FakeCredential
    attr_reader :id, :public_key, :sign_count, :verification_arguments

    def initialize(id:, public_key: "public-key", sign_count: 1, verification_error: nil)
      @id = id
      @public_key = public_key
      @sign_count = sign_count
      @verification_error = verification_error
    end

    def verify(challenge, **arguments)
      @verification_arguments = arguments.merge(challenge: challenge)
      raise @verification_error if @verification_error

      true
    end
  end

  setup do
    @user = User.create!(email: "privileged-auth@example.com")
    @user_session = UserSession.start!(user: @user, ip_address: "127.0.0.1", user_agent: "Test Browser")
  end

  test "assertion options require user verification and bind one ceremony to session and operation" do
    @user.passkey_credentials.create!(name: "Laptop", webauthn_id: "credential-1", public_key: "public-key", sign_count: 0)
    captured_options = nil

    with_stubbed_method(WebAuthn::Credential, :options_for_get, ->(**options) { captured_options = options; FakeOptions.new("challenge-1") }) do
      result = PasskeyAuthentication.assertion_options!(
        user: @user,
        user_session: @user_session,
        operation: "decision:42"
      )

      assert_equal "challenge-1", result.challenge
    end

    assert_equal "required", captured_options[:user_verification]
    assert_equal [ "credential-1" ], captured_options[:allow]
    ceremony = PasskeyCeremony.last
    assert_equal @user, ceremony.user
    assert_equal @user_session, ceremony.user_session
    assert_equal "decision:42", ceremony.operation
    assert_in_delta 5.minutes.from_now, ceremony.expires_at, 2.seconds
  end

  test "a valid elevation assertion consumes its ceremony and elevates only the current session" do
    passkey = @user.passkey_credentials.create!(name: "Laptop", webauthn_id: "credential-1", public_key: "public-key", sign_count: 1)
    other_session = UserSession.start!(user: @user, ip_address: "127.0.0.2", user_agent: "Other Browser")
    ceremony = PasskeyCeremony.create!(
      user: @user,
      user_session: @user_session,
      operation: "elevation",
      challenge: "challenge-1",
      expires_at: 5.minutes.from_now
    )
    credential = FakeCredential.new(id: passkey.webauthn_id, sign_count: 2)

    with_stubbed_method(WebAuthn::Credential, :from_get, ->(*) { credential }) do
      PasskeyAuthentication.verify_assertion!(
        user: @user,
        user_session: @user_session,
        operation: "elevation",
        credential_params: { "id" => passkey.webauthn_id }
      )
    end

    assert ceremony.reload.consumed_at
    assert @user_session.reload.elevated?
    assert_not other_session.reload.elevated?
    assert_equal 2, passkey.reload.sign_count
    assert passkey.last_used_at
    assert_equal true, credential.verification_arguments[:user_verification]
  end

  test "a failed assertion consumes the challenge and cannot be replayed" do
    passkey = @user.passkey_credentials.create!(name: "Laptop", webauthn_id: "credential-1", public_key: "public-key")
    ceremony = PasskeyCeremony.create!(
      user: @user,
      user_session: @user_session,
      operation: "elevation",
      challenge: "challenge-1",
      expires_at: 5.minutes.from_now
    )
    credential = FakeCredential.new(id: passkey.webauthn_id, verification_error: WebAuthn::Error.new("invalid"))

    with_stubbed_method(WebAuthn::Credential, :from_get, ->(*) { credential }) do
      assert_raises(PasskeyAuthentication::Error) do
        PasskeyAuthentication.verify_assertion!(
          user: @user,
          user_session: @user_session,
          operation: "elevation",
          credential_params: { "id" => passkey.webauthn_id }
        )
      end

      assert_raises(PasskeyAuthentication::CeremonyUnavailable) do
        PasskeyAuthentication.verify_assertion!(
          user: @user,
          user_session: @user_session,
          operation: "elevation",
          credential_params: { "id" => passkey.webauthn_id }
        )
      end
    end

    assert ceremony.reload.consumed_at
    assert_not @user_session.reload.elevated?
  end

  test "fresh step-up is short lived and bound to the exact operation" do
    @user_session.step_up!("identity_reveal:12")

    assert @user_session.fresh_step_up?("identity_reveal:12")
    assert_not @user_session.fresh_step_up?("decision:12")

    @user_session.update!(step_up_verified_at: 5.minutes.ago - 1.second)
    assert_not @user_session.fresh_step_up?("identity_reveal:12")
  end

  test "deleting a pruned session also removes its short-lived ceremonies" do
    ceremony = PasskeyCeremony.create!(
      user: @user,
      user_session: @user_session,
      operation: "elevation",
      challenge: "challenge-1",
      expires_at: 1.minute.ago
    )

    @user_session.delete

    assert_not PasskeyCeremony.exists?(ceremony.id)
  end

  test "bootstrap registration consumes the link, stores the passkey, and elevates the session" do
    raw_token, enrollment_link = PasskeyEnrollmentLink.issue!(user: @user)
    assert_equal enrollment_link, PasskeyEnrollmentLink.find_usable(raw_token)

    creation_options = nil
    with_stubbed_method(WebAuthn::Credential, :options_for_create, ->(**options) { creation_options = options; FakeOptions.new("registration-challenge") }) do
      PasskeyAuthentication.registration_options!(enrollment_link: enrollment_link, user_session: @user_session)
    end

    assert_equal "required", creation_options.dig(:authenticator_selection, :user_verification)
    assert_equal "preferred", creation_options.dig(:authenticator_selection, :resident_key)
    assert_equal "none", creation_options[:attestation]

    credential = FakeCredential.new(id: "new-credential", public_key: "new-public-key", sign_count: 3)
    with_stubbed_method(WebAuthn::Credential, :from_create, ->(*) { credential }) do
      passkey = PasskeyAuthentication.register!(
        enrollment_link: enrollment_link,
        user_session: @user_session,
        credential_params: { "response" => { "transports" => [ "internal", "hybrid" ] } },
        name: "Phone"
      )

      assert_equal "Phone", passkey.name
      assert_equal [ "internal", "hybrid" ], passkey.transports_json
    end

    assert enrollment_link.reload.used_at
    assert @user_session.reload.elevated?
    assert_nil PasskeyEnrollmentLink.find_usable(raw_token)
  end

  private

  def with_stubbed_method(object, method_name, replacement)
    original = object.method(method_name)
    object.define_singleton_method(method_name, replacement)
    yield
  ensure
    object.define_singleton_method(method_name, original)
  end
end
