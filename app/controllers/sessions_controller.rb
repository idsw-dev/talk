class SessionsController < ApplicationController
  def new
    @return_to = params[:return_to]
  end

  def create
    LoginLinkRateLimiter.check!(email: params[:email], ip: request.remote_ip)

    raw_token, login_token = LoginToken.issue!(
      email: params[:email],
      ip: request.remote_ip,
      user_agent: request.user_agent
    )

    AuditLog.record(action: "login_link.requested", target: login_token, conference: current_conference, request: request, metadata: { email: login_token.email })

    EmailDeliveryService.enqueue!(
      conference: current_conference,
      template_key: "login_link",
      recipient_email: login_token.email,
      variables: {
        login_url: magic_link_url(raw_token, return_to: params[:return_to]),
        expires_at: login_token.expires_at.to_fs(:long)
      },
      deliverable: login_token
    )

    AuditLog.record(action: "login_link.queued", target: login_token, conference: current_conference, request: request)
    redirect_to new_session_path, notice: "Check your email for a sign-in link."
  rescue ActiveRecord::RecordInvalid => error
    @return_to = params[:return_to]
    flash.now[:alert] = error.record.errors.full_messages.to_sentence
    render :new, status: :unprocessable_entity
  rescue LoginLinkRateLimiter::TooManyRequests => error
    AuditLog.record(action: "login_link.rate_limited", conference: current_conference, request: request, metadata: { email: params[:email] })
    @return_to = params[:return_to]
    flash.now[:alert] = error.message
    render :new, status: :too_many_requests
  end

  def destroy
    sign_out
    redirect_to root_path, notice: "Signed out."
  end
end
