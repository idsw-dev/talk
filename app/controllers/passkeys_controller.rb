class PasskeysController < ApplicationController
  before_action :require_user!

  def index
    @passkeys = current_user.passkey_credentials.order(created_at: :desc)
  end

  def add
    return unless require_fresh_step_up!(PasskeyOperation.add_passkey, return_to: passkeys_path)
    raw_token, = PasskeyEnrollmentLink.issue!(user: current_user, purpose: "bootstrap")
    redirect_to passkey_enrollment_path(raw_token), notice: "Name and enroll the new passkey."
  end

  def destroy
    passkey = current_user.passkey_credentials.find(params[:id])
    if current_user.passkey_credentials.count == 1
      redirect_to passkeys_path, alert: "You cannot delete your last passkey. Use console recovery if every passkey is lost."
      return
    end
    operation = PasskeyOperation.delete_passkey(passkey)
    return unless require_fresh_step_up!(operation, return_to: passkeys_path)

    deleted = false
    current_user.with_lock do
      if current_user.passkey_credentials.count > 1
        passkey.destroy!
        current_user.user_sessions.active.update_all(revoked_at: Time.current, updated_at: Time.current)
        deleted = true
      end
    end
    unless deleted
      redirect_to passkeys_path, alert: "You cannot delete your last passkey. Use console recovery if every passkey is lost."
      return
    end
    AuditLog.record(action: "passkey.deleted", actor: current_user, target: passkey, conference: current_conference, request: request)
    SecurityNotification.enqueue!(user: current_user, event: "Passkey deleted; all sessions revoked", conference: current_conference, request_context: { ip: request.remote_ip, user_agent: request.user_agent })
    cookies.delete(:idsw_session_id)
    redirect_to new_session_path, notice: "Passkey deleted. Sign in again on every device."
  end
end
