class PasskeyVerificationsController < ApplicationController
  before_action :require_user!

  def new
    @return_to = safe_return_to
    @operation = requested_operation
  end

  def options
    options = PasskeyAuthentication.assertion_options!(user: current_user, user_session: @current_user_session, operation: requested_operation)
    AuditLog.record(action: "passkey.authentication.started", actor: current_user, target: @current_user_session, conference: current_conference, request: request)
    render json: options
  rescue PasskeyAuthentication::CredentialUnavailable
    render json: { error: "No passkey is enrolled for this account. Ask an operator for a bootstrap enrollment link." }, status: :unprocessable_entity
  end

  def create
    passkey = PasskeyAuthentication.verify_assertion!(
      user: current_user,
      user_session: @current_user_session,
      operation: requested_operation,
      credential_params: passkey_credential_params
    )
    AuditLog.record(action: "passkey.authentication.succeeded", actor: current_user, target: passkey, conference: current_conference, request: request)
    action = requested_operation == PasskeyAuthentication::ELEVATION_OPERATION ? "session.elevated" : "session.step_up"
    AuditLog.record(action: action, actor: current_user, target: @current_user_session, conference: current_conference, request: request, metadata: { operation: requested_operation })
    render json: { redirect_url: safe_return_to || root_path }
  rescue PasskeyAuthentication::Error, ActionController::ParameterMissing => error
    AuditLog.record(action: "passkey.authentication.failed", actor: current_user, conference: current_conference, request: request, metadata: { error_class: error.class.name })
    render json: { error: "Passkey verification failed. Start again and retry." }, status: :unprocessable_entity
  end

  private

  def safe_return_to
    path = params[:return_to].to_s
    return if path.blank? || !path.start_with?("/") || path.start_with?("//")
    return if path.match?(/[\\\x00-\x1f\x7f]/)

    uri = URI.parse(path)
    uri.host.nil? && uri.scheme.nil? ? path : nil
  rescue URI::InvalidURIError
    nil
  end

  def requested_operation
    operation = params[:operation].presence || PasskeyAuthentication::ELEVATION_OPERATION
    operation.match?(/\A[a-z_]+(?::[a-z0-9_]+)*\z/) ? operation : PasskeyAuthentication::ELEVATION_OPERATION
  end
end
