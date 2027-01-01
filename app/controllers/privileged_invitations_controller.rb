class PrivilegedInvitationsController < ApplicationController
  before_action :require_user!
  before_action :load_invitation

  def show
  end

  def create
    @invitation.accept!(current_user)
    AuditLog.record(action: "privileged_invitation.accepted", actor: current_user, target: @invitation, conference: @invitation.conference, request: request)
    if @invitation.role == "program_lead" && current_user.passkey_credentials.any?
      @invitation.activate_role!
      AuditLog.record(action: "privileged_role.activated", actor: current_user, target: @invitation, conference: @invitation.conference, request: request, metadata: { role: @invitation.role })
      redirect_to root_path, notice: "Privileged role activated. Verify your passkey to use it."
    else
      raw_token, = PasskeyEnrollmentLink.issue!(user: current_user, purpose: "bootstrap", privileged_invitation: @invitation)
      redirect_to passkey_enrollment_path(raw_token), notice: "Enroll a passkey to activate the invited role."
    end
  end

  private

  def load_invitation
    @invitation = PrivilegedInvitation.find_usable(params[:token])
    return if @invitation&.email == current_user.email
    redirect_to root_path, alert: "That invitation is invalid, expired, or belongs to another account."
  end
end
