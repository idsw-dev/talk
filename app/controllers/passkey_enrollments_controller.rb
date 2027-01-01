class PasskeyEnrollmentsController < ApplicationController
  before_action :require_user!
  before_action :load_enrollment_link

  def show
  end

  def options
    options = PasskeyAuthentication.registration_options!(enrollment_link: @enrollment_link, user_session: @current_user_session)
    AuditLog.record(action: "passkey.enrollment.started", actor: current_user, target: @enrollment_link, conference: current_conference, request: request)
    render json: options
  rescue PasskeyAuthentication::Error => error
    enrollment_failure(error)
  end

  def create
    passkey = PasskeyAuthentication.register!(
      enrollment_link: @enrollment_link,
      user_session: @current_user_session,
      credential_params: passkey_credential_params,
      name: params[:name].presence || "Passkey"
    )
    AuditLog.record(action: "passkey.enrollment.succeeded", actor: current_user, target: passkey, conference: current_conference, request: request, metadata: { purpose: @enrollment_link.purpose })
    AuditLog.record(action: "session.elevated", actor: current_user, target: @current_user_session, conference: current_conference, request: request)
    if (invitation = @enrollment_link.privileged_invitation)
      AuditLog.record(action: "privileged_role.activated", actor: current_user, target: invitation, conference: invitation.conference, request: request, metadata: { role: invitation.role })
    end
    SecurityNotification.enqueue!(user: current_user, event: "Passkey added", conference: current_conference, request_context: { ip: request.remote_ip, user_agent: request.user_agent })
    render json: { redirect_url: root_path }
  rescue PasskeyAuthentication::Error, ActionController::ParameterMissing, ActiveRecord::RecordInvalid => error
    enrollment_failure(error)
  end

  private

  def load_enrollment_link
    @enrollment_link = PasskeyEnrollmentLink.find_usable(params[:token])
    return if @enrollment_link&.user_id == current_user.id

    AuditLog.record(action: "passkey.enrollment.rejected", actor: current_user, conference: current_conference, request: request)
    redirect_to root_path, alert: "That passkey enrollment link is invalid, expired, or belongs to another account."
  end

  def enrollment_failure(error)
    AuditLog.record(action: "passkey.enrollment.failed", actor: current_user, target: @enrollment_link, conference: current_conference, request: request, metadata: { error_class: error.class.name })
    render json: { error: "Passkey enrollment failed. Start again and retry." }, status: :unprocessable_entity
  end
end
