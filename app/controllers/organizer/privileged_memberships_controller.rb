module Organizer
  class PrivilegedMembershipsController < BaseController
    def index
      @organizer_roles = current_conference.user_roles.where(role: %w[owner organizer]).includes(:user).order(:role, :created_at)
      @pending_organizer_invitations = current_conference.privileged_invitations.usable.where(role: "organizer").order(created_at: :desc)
      @other_roles = current_conference.user_roles.where(role: "program_lead").includes(:user).order(:created_at)
      @other_invitations = current_conference.privileged_invitations.where(role: "program_lead").order(created_at: :desc).limit(50)
    end

    def create
      return unless params[:role] == "organizer" || require_owner!

      operation = PasskeyOperation.privileged_role(params[:role], params[:email])
      return unless require_fresh_step_up!(operation, return_to: organizer_privileged_memberships_path)
      if params[:role] == "organizer"
        invite_organizer
      elsif params[:role] == "owner"
        promote_owner
      else
        invite_privileged_user
      end
    rescue OrganizerMembershipManager::Unauthorized
      redirect_to root_path, alert: "Owner access is required."
    rescue ActiveRecord::RecordInvalid => error
      redirect_to organizer_privileged_memberships_path, alert: error.record.errors.full_messages.to_sentence
    end

    def destroy
      role = current_conference.user_roles.find_by!(user_id: params[:id], role: params[:role])
      return unless role.role == "organizer" || require_owner!

      operation = PasskeyOperation.remove_role(role)
      return unless require_fresh_step_up!(operation, return_to: organizer_privileged_memberships_path)
      if role.role.in?(%w[owner organizer])
        retained_access = current_conference.user_roles.where(user: role.user, role: %w[owner organizer]).where.not(id: role.id).exists?
        membership_manager.remove!(membership: role)
        message = if retained_access
          "#{role.role.humanize} membership removed. The user's other membership still grants organizer access. Historical work was retained."
        else
          "#{role.role.humanize} access removed. The user account and its proposals, reviews, assignments, and audit history were retained."
        end
        redirect_to organizer_privileged_memberships_path, notice: message
      else
        remove_other_role(role)
      end
    rescue OrganizerMembershipManager::SelfRemoval
      redirect_to organizer_privileged_memberships_path, alert: "You cannot remove your own organizer access. Ask another organizer or owner to make this change."
    rescue OrganizerMembershipManager::LastOrganizer
      redirect_to organizer_privileged_memberships_path, alert: "This is the last organizer-capable membership. Add another owner or organizer before removing it."
    rescue OrganizerMembershipManager::Unauthorized
      redirect_to root_path, alert: "Owner access is required."
    rescue ActiveRecord::RecordNotDestroyed => error
      redirect_to organizer_privileged_memberships_path, alert: error.record.errors.full_messages.to_sentence
    end

    def revoke_sessions
      return unless require_owner!

      user = User.find(params[:id])
      unless user.user_roles.where(conference: current_conference, role: UserRole::PASSKEY_PROTECTED_ROLES).exists?
        redirect_to organizer_privileged_memberships_path, alert: "Global revocation is limited to privileged users."
        return
      end
      operation = PasskeyOperation.revoke_sessions(user)
      return unless require_fresh_step_up!(operation, return_to: organizer_privileged_memberships_path)
      reason = params[:reason].to_s.strip
      if reason.blank?
        redirect_to organizer_privileged_memberships_path, alert: "A reason is required because this signs the user out across every conference."
        return
      end
      user.user_sessions.active.update_all(revoked_at: Time.current, updated_at: Time.current)
      AuditLog.record(action: "sessions.globally_revoked", actor: current_user, target: user, conference: current_conference, request: request, metadata: { reason: reason })
      SecurityNotification.enqueue!(user: user, event: "All account sessions revoked: #{reason}", conference: current_conference, request_context: { ip: request.remote_ip, user_agent: request.user_agent })
      redirect_to organizer_privileged_memberships_path, notice: "All sessions revoked across every conference."
    end

    def revoke_invitation
      invitation = current_conference.privileged_invitations.find(params[:invitation_id])
      return unless invitation.role == "organizer" || require_owner!

      return unless require_fresh_step_up!(PasskeyOperation.revoke_invitation(invitation), return_to: organizer_privileged_memberships_path)
      if invitation.role == "organizer"
        membership_manager.revoke_invitation!(invitation: invitation)
      else
        if invitation.accepted_at?
          redirect_to organizer_privileged_memberships_path, alert: "An accepted invitation cannot be revoked. Remove the role instead."
          return
        end
        invitation.update!(revoked_at: Time.current)
        AuditLog.record(action: "privileged_invitation.revoked", actor: current_user, target: invitation, conference: current_conference, request: request)
      end
      redirect_to organizer_privileged_memberships_path, notice: "Invitation revoked."
    rescue OrganizerMembershipManager::InvitationUnavailable
      redirect_to organizer_privileged_memberships_path, alert: "Only a pending organizer invitation can be revoked."
    end

    private

    def require_owner!
      return true if current_user.role?(:owner, current_conference)
      redirect_to root_path, alert: "Owner access is required."
      false
    end

    def promote_owner
      user = User.find_by!(email: params[:email].to_s.strip.downcase)
      raise ActiveRecord::RecordInvalid, user unless user.role?(:organizer, current_conference)
      role = user.ensure_role!(:owner, current_conference)
      AuditLog.record(action: "owner.promoted", actor: current_user, target: role, conference: current_conference, request: request)
      redirect_to organizer_privileged_memberships_path, notice: "Organizer promoted to owner."
    end

    def invite_organizer
      raw_token, invitation = membership_manager.invite!(email: params[:email])
      enqueue_privileged_invitation(raw_token, invitation)
      AuditLog.record(action: "privileged_invitation.queued", actor: current_user, target: invitation, conference: current_conference, request: request, metadata: { role: "organizer" })
      redirect_to organizer_privileged_memberships_path, notice: "Organizer invitation queued. Resending automatically revokes the previous invitation."
    end

    def invite_privileged_user
      existing_user = User.find_by(email: params[:email].to_s.strip.downcase)
      if params[:role] == "program_lead" && existing_user&.passkey_credentials&.any?
        role = existing_user.ensure_role!(:program_lead, current_conference)
        AuditLog.record(action: "privileged_role.activated", actor: current_user, target: role, conference: current_conference, request: request, metadata: { role: "program_lead", existing_passkey: true })
        redirect_to organizer_privileged_memberships_path, notice: "Program lead activated using the account's existing passkey enrollment."
        return
      end

      raw_token, invitation = PrivilegedInvitation.issue!(conference: current_conference, invited_by: current_user, email: params[:email], role: params[:role])
      enqueue_privileged_invitation(raw_token, invitation)
      AuditLog.record(action: "privileged_invitation.queued", actor: current_user, target: invitation, conference: current_conference, request: request)
      redirect_to organizer_privileged_memberships_path, notice: "Invitation queued. Resending automatically revokes the previous invitation."
    end

    def enqueue_privileged_invitation(raw_token, invitation)
      template = current_conference.email_templates.find_or_create_by!(template_key: "privileged_invitation") do |record|
        record.subject = "Privileged invitation for %{conference_name}"
        record.body = "You were invited as %{role} for %{conference_name}. Sign in with the invited email, then accept: %{invitation_url}\n\nThis invitation expires at %{expires_at}."
      end
      EmailDeliveryService.enqueue!(conference: current_conference, template_key: template.template_key, recipient_email: invitation.email, variables: { role: invitation.role.humanize, conference_name: current_conference.name, invitation_url: privileged_invitation_url(raw_token), expires_at: invitation.expires_at.to_fs(:long) }, deliverable: invitation)
    end

    def remove_other_role(role)
      role.destroy!
      AuditLog.record(action: "privileged_role.removed", actor: current_user, target: role, conference: current_conference, request: request)
      redirect_to organizer_privileged_memberships_path, notice: "Role removed."
    end

    def membership_manager
      @membership_manager ||= OrganizerMembershipManager.new(conference: current_conference, actor: current_user, request: request)
    end
  end
end
