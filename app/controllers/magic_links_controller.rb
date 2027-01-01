class MagicLinksController < ApplicationController
  def show
    user = LoginToken.consume(params[:token])

    if user
      user.ensure_role!(:speaker, current_conference)
      sign_in(user)
      AuditLog.record(action: "login_link.consumed", actor: user, conference: current_conference, request: request)
      redirect_to safe_return_to || speaker_dashboard_path, notice: "Signed in."
    else
      AuditLog.record(action: "login_link.rejected", conference: current_conference, request: request)
      redirect_to new_session_path, alert: "That sign-in link is invalid or expired."
    end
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
end
