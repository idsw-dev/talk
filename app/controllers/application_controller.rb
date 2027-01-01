class ApplicationController < ActionController::Base
  # Only allow modern browsers supporting webp images, web push, badges, import maps, CSS nesting, and CSS :has.
  allow_browser versions: :modern

  # Changes to the importmap will invalidate the etag for HTML responses
  stale_when_importmap_changes

  helper_method :current_user, :current_conference, :signed_in?, :organizer?, :reviewer?, :review_access?, :program_lead?, :privileged_role?, :privileged_elevated?, :ready_draft_proposal_count

  before_action :load_current_user

  private

  def current_conference
    @current_conference ||= Conference.current
  end

  def current_user
    @current_user
  end

  def signed_in?
    current_user.present?
  end

  def ready_draft_proposal_count
    return 0 unless current_conference&.cfp_deadline_approaching?

    @ready_draft_proposal_count ||= current_user&.speaker_profile&.proposals&.where(status: "draft")&.count(&:ready_to_submit?) || 0
  end

  def organizer?
    privileged_elevated? && (current_user.role?(:owner, current_conference) || current_user.role?(:organizer, current_conference))
  end

  def privileged_role?
    signed_in? && current_user.user_roles.where(conference: current_conference, role: UserRole::PASSKEY_PROTECTED_ROLES).exists?
  end

  def privileged_elevated?
    @current_user_session&.elevated? || false
  end

  def reviewer?
    signed_in? && current_user.role?(:reviewer, current_conference)
  end

  def review_access?
    reviewer? || organizer?
  end

  def program_lead?
    privileged_elevated? && current_user.role?(:program_lead, current_conference)
  end

  def require_user!
    return true if signed_in?

    message = @session_expired ? "Your session expired. Sign in to continue." : "Sign in to continue."
    redirect_to new_session_path(return_to: request.fullpath), alert: message
    false
  end

  def require_organizer!
    return unless require_user!
    return if organizer?

    if current_user.role?(:owner, current_conference) || current_user.role?(:organizer, current_conference)
      redirect_to new_passkey_verification_path(return_to: request.fullpath), alert: "Verify a passkey to use organizer access."
      return
    end

    redirect_to root_path, alert: "Organizer access is required."
  end

  def require_reviewer!
    return unless require_user!
    return if reviewer?

    redirect_to root_path, alert: "Reviewer access is required."
  end

  def require_review_access!
    return unless require_user!
    return if review_access?

    if current_user.role?(:owner, current_conference) || current_user.role?(:organizer, current_conference)
      redirect_to new_passkey_verification_path(return_to: request.fullpath), alert: "Verify a passkey to review proposals."
      return
    end

    redirect_to root_path, alert: "Reviewer or organizer access is required."
  end

  def require_program_lead!
    return unless require_user!
    return if program_lead?

    if current_user.role?(:program_lead, current_conference)
      redirect_to new_passkey_verification_path(return_to: request.fullpath), alert: "Verify a passkey to use program-lead access."
      return
    end

    redirect_to root_path, alert: "Program-lead access is required."
  end

  def require_fresh_step_up!(operation, return_to: request.fullpath)
    return true if @current_user_session&.fresh_step_up?(operation)

    redirect_to new_passkey_verification_path(return_to: return_to, operation: operation), alert: "Verify your passkey again to continue."
    false
  end

  def passkey_credential_params
    params.require(:credential).permit(
      :id,
      :rawId,
      :type,
      :authenticatorAttachment,
      response: [ :clientDataJSON, :attestationObject, :authenticatorData, :signature, :userHandle, :publicKey, :publicKeyAlgorithm, { transports: [] } ],
      clientExtensionResults: {}
    ).to_h
  end

  def sign_in(user)
    user_session = UserSession.start!(user: user, ip_address: request.remote_ip, user_agent: request.user_agent)
    cookies.signed[:idsw_session_id] = {
      value: user_session.session_id,
      httponly: true,
      secure: Rails.env.production?,
      same_site: :lax,
      expires: user_session.expires_at
    }
    user.update!(last_login_at: Time.current)
    @current_user_session = user_session
    @current_user = user
    AuditLog.record(action: "session.created", actor: user, target: user_session, conference: current_conference, request: request)
  end

  def sign_out
    @current_user_session&.revoke!
    cookies.delete(:idsw_session_id)
    @current_user = nil
  end

  def load_current_user
    session_id = cookies.signed[:idsw_session_id]
    return if session_id.blank?

    user_session = UserSession.includes(:user).find_by(session_id: session_id)
    if user_session.blank? || !user_session.active?
      cookies.delete(:idsw_session_id)
      @session_expired = user_session.present?
      return
    end

    @current_user_session = user_session
    user_session.touch_seen!
    @current_user = user_session.user
  end
end
