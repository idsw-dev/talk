require "test_helper"

class PrivilegedMembershipFlowTest < ActionDispatch::IntegrationTest
  setup do
    Conference.destroy_all
    @conference = Conference.create!(name: "Security Conf", slug: "security-conf", timezone: "Asia/Jakarta")
    @conference.create_cfp_setting!
    @conference.email_templates.create!(template_key: "login_link", subject: "Login", body: "%{login_url}")
  end

  test "owner invitation needs exact step-up and direct owner invitation is forbidden" do
    owner = sign_in_as("owner@example.com")
    owner.ensure_role!(:owner, @conference)
    elevate_session

    post organizer_privileged_memberships_path, params: { email: "new-organizer@example.com", role: "organizer" }
    operation = PasskeyOperation.privileged_role("organizer", "new-organizer@example.com")
    assert_redirected_to new_passkey_verification_path(return_to: organizer_privileged_memberships_path, operation: operation)

    UserSession.last.step_up!(operation)
    post organizer_privileged_memberships_path, params: { email: "new-organizer@example.com", role: "organizer" }
    assert_redirected_to organizer_privileged_memberships_path
    invitation = PrivilegedInvitation.last
    assert_equal "organizer", invitation.role
    assert EmailDelivery.where(template_key: "privileged_invitation", recipient_email: invitation.email).exists?

    UserSession.last.step_up!(PasskeyOperation.revoke_invitation(invitation))
    post revoke_invitation_organizer_privileged_memberships_path, params: { invitation_id: invitation.id }
    assert invitation.reload.revoked_at

    forbidden = PrivilegedInvitation.new(conference: @conference, invited_by: owner, email: "owner2@example.com", role: "owner", token_digest: "x", expires_at: 1.day.from_now)
    assert_not forbidden.valid?
  end

  test "invited existing passkey user proves email then activates role" do
    owner = User.create!(email: "inviter@example.com")
    raw_token, invitation = PrivilegedInvitation.issue!(conference: @conference, invited_by: owner, email: "existing-passkey@example.com", role: "program_lead")
    invited = sign_in_as("existing-passkey@example.com")
    invited.passkey_credentials.create!(name: "Phone", webauthn_id: "existing-id", public_key: "key")

    post privileged_invitation_path(raw_token)

    assert_redirected_to root_path
    assert invited.role?(:program_lead, @conference)
    assert invitation.reload.accepted_at
  end

  test "organizer invitation requires invitation-bound enrollment even with an existing passkey" do
    owner = User.create!(email: "organizer-inviter@example.com")
    raw_token, invitation = PrivilegedInvitation.issue!(conference: @conference, invited_by: owner, email: "existing-organizer@example.com", role: "organizer")
    invited = sign_in_as("existing-organizer@example.com")
    invited.passkey_credentials.create!(name: "Existing", webauthn_id: "organizer-existing-id", public_key: "key")

    post privileged_invitation_path(raw_token)

    assert_response :redirect
    assert_not invited.role?(:organizer, @conference)
    assert invitation.reload.accepted_at
    assert invitation.passkey_enrollment_link
  end

  test "owner immediately activates program lead when account already has a passkey" do
    owner = sign_in_as("activation-owner@example.com")
    owner.ensure_role!(:owner, @conference)
    elevate_session
    lead = User.create!(email: "ready-lead@example.com")
    lead.passkey_credentials.create!(name: "Ready", webauthn_id: "ready-id", public_key: "ready-key")
    UserSession.last.step_up!(PasskeyOperation.privileged_role("program_lead", lead.email))

    post organizer_privileged_memberships_path, params: { email: lead.email, role: "program_lead" }

    assert_redirected_to organizer_privileged_memberships_path
    assert lead.role?(:program_lead, @conference)
    assert_not PrivilegedInvitation.where(email: lead.email, role: "program_lead").exists?
  end

  test "last owner cannot be removed" do
    owner = sign_in_as("last-owner@example.com")
    owner.ensure_role!(:owner, @conference)
    elevate_session
    role = owner.user_roles.find_by!(conference: @conference, role: "owner")
    UserSession.last.step_up!(PasskeyOperation.remove_role(role))

    delete organizer_privileged_membership_path(owner, role: "owner")

    assert_redirected_to organizer_privileged_memberships_path
    assert owner.role?(:owner, @conference)
    assert_not owner.user_roles.find_by!(conference: @conference, role: "owner").destroy
  end

  test "owner cannot remove their own organizer membership" do
    owner = sign_in_as("self-removing-owner@example.com")
    owner.ensure_role!(:owner, @conference)
    organizer_role = owner.ensure_role!(:organizer, @conference)
    elevate_session
    UserSession.last.step_up!(PasskeyOperation.remove_role(organizer_role))

    delete organizer_privileged_membership_path(owner, role: "organizer")

    assert_redirected_to organizer_privileged_memberships_path
    assert_equal "You cannot remove your own organizer access. Ask another organizer or owner to make this change.", flash[:alert]
    assert owner.role?(:organizer, @conference)
  end

  test "organizer can view invite and remove another organizer" do
    organizer = sign_in_as("organizer-manager@example.com")
    organizer.ensure_role!(:organizer, @conference)
    target = User.create!(email: "organizer-target@example.com")
    target_role = target.ensure_role!(:organizer, @conference)
    elevate_session

    get organizer_privileged_memberships_path
    assert_response :success

    invite_operation = PasskeyOperation.privileged_role("organizer", "invitee@example.com")
    UserSession.last.step_up!(invite_operation)
    post organizer_privileged_memberships_path, params: { email: "invitee@example.com", role: "organizer" }
    assert_redirected_to organizer_privileged_memberships_path
    assert PrivilegedInvitation.where(email: "invitee@example.com", role: "organizer").exists?

    UserSession.last.step_up!(PasskeyOperation.remove_role(target_role))
    delete organizer_privileged_membership_path(target, role: "organizer")
    assert_redirected_to organizer_privileged_memberships_path
    assert_not target.role?(:organizer, @conference)
  end

  test "non-organizer cannot view or mutate organizer access" do
    reviewer = sign_in_as("ordinary-reviewer@example.com")
    reviewer.ensure_role!(:reviewer, @conference)

    get organizer_privileged_memberships_path
    assert_redirected_to root_path
    post organizer_privileged_memberships_path, params: { email: "invitee@example.com", role: "organizer" }
    assert_redirected_to root_path
    assert_not PrivilegedInvitation.where(email: "invitee@example.com").exists?
  end

  test "last passkey cannot be deleted and deleting another revokes every session" do
    user = sign_in_as("passkey-owner@example.com")
    first = user.passkey_credentials.create!(name: "Phone", webauthn_id: "phone-id", public_key: "phone-key")

    delete passkey_path(first)
    assert_redirected_to passkeys_path
    assert first.reload

    second = user.passkey_credentials.create!(name: "Key", webauthn_id: "key-id", public_key: "key-key")
    UserSession.last.step_up!(PasskeyOperation.delete_passkey(second))
    delete passkey_path(second)

    assert_redirected_to new_session_path
    assert_not PasskeyCredential.exists?(second.id)
    assert_empty user.user_sessions.active
    assert EmailDelivery.where(template_key: "security_notification", recipient_email: user.email).exists?
  end

  test "console recovery revokes credentials and sessions before issuing link" do
    user = User.create!(email: "recovery@example.com")
    user.passkey_credentials.create!(name: "Lost", webauthn_id: "lost-id", public_key: "lost-key")
    UserSession.start!(user: user, ip_address: "127.0.0.1", user_agent: "Browser")

    raw_token, link = PasskeyRecovery.start!(user: user, conference: @conference)

    assert_empty user.passkey_credentials.reload
    assert_empty user.user_sessions.active
    assert_equal "recovery", link.purpose
    assert_equal link, PasskeyEnrollmentLink.find_usable(raw_token)
    assert AuditEvent.where(action: "passkey.recovery_started", target_id: user.id).exists?
  end

  test "owner globally revokes a privileged user's sessions with reason and notification" do
    owner = sign_in_as("revoking-owner@example.com")
    owner.ensure_role!(:owner, @conference)
    elevate_session
    owner_session = UserSession.find_by!(user: owner)
    target = User.create!(email: "revoked-organizer@example.com")
    target.ensure_role!(:organizer, @conference)
    2.times { UserSession.start!(user: target, ip_address: "127.0.0.1", user_agent: "Browser") }
    owner_session.step_up!(PasskeyOperation.revoke_sessions(target))

    post revoke_sessions_organizer_privileged_membership_path(target), params: { reason: "Suspected lost device" }

    assert_redirected_to organizer_privileged_memberships_path
    assert_empty target.user_sessions.active
    assert EmailDelivery.where(template_key: "security_notification", recipient_email: target.email).exists?
    notification = EmailDelivery.where(template_key: "security_notification", recipient_email: target.email).last
    assert_includes notification.body_snapshot, "127.0.0.x"
    assert_not_includes notification.body_snapshot, "127.0.0.1"
    audit = AuditEvent.where(action: "sessions.globally_revoked", target_id: target.id).last
    assert_equal "Suspected lost device", audit.metadata_json["reason"]
  end

  test "magic-link return path rejects browser-normalized external redirects" do
    post session_path, params: { email: "redirect@example.com", return_to: "/\\evil.example/path" }
    get URI.parse(EmailDelivery.last.body_snapshot).request_uri

    assert_redirected_to speaker_dashboard_path
  end

  private

  def sign_in_as(email)
    post session_path, params: { email: email }
    get URI.parse(EmailDelivery.last.body_snapshot).request_uri
    follow_redirect!
    User.find_by!(email: email)
  end

  def elevate_session
    UserSession.last.elevate!
  end
end
