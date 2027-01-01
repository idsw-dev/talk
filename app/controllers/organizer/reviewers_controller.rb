module Organizer
  class ReviewersController < BaseController
    def index
      @reviewer_roles = current_conference.user_roles
        .where(role: %w[reviewer organizer])
        .includes(:user)
        .joins(:user)
        .order("users.email", :role)
      @assignment_counts = current_conference.reviewer_assignments.group(:reviewer_id).count
    end

    def create
      operation = PasskeyOperation.add_reviewer(params[:email])
      return unless require_fresh_step_up!(operation, return_to: organizer_reviewers_path)
      user = User.find_or_create_by!(email: params[:email].to_s.strip.downcase)
      role = user.ensure_role!(:reviewer, current_conference)
      raw_token, login_token = LoginToken.issue!(email: user.email, ip: request.remote_ip, user_agent: request.user_agent)
      invitation_template
      EmailDeliveryService.enqueue!(
        conference: current_conference,
        template_key: "reviewer_invitation",
        recipient_email: user.email,
        variables: {
          conference_name: current_conference.name,
          review_url: magic_link_url(raw_token, return_to: reviewer_queue_path),
          expires_at: login_token.expires_at.to_fs(:long)
        },
        deliverable: role
      )
      AuditLog.record(action: "reviewer_role.granted", actor: current_user, target: role, conference: current_conference, request: request, metadata: { email: user.email })
      AuditLog.record(action: "reviewer_invitation.queued", actor: current_user, target: role, conference: current_conference, request: request)
      redirect_to organizer_reviewers_path, notice: "Reviewer added and invitation queued."
    rescue ActiveRecord::RecordInvalid => error
      redirect_to organizer_reviewers_path, alert: error.record.errors.full_messages.to_sentence
    end

    def destroy
      role = current_conference.user_roles.find_by!(user_id: params[:id], role: removable_role)
      return unless require_fresh_step_up!(PasskeyOperation.remove_reviewer(role), return_to: organizer_reviewers_path)

      if role.role == "organizer"
        membership_manager.remove!(membership: role)
      else
        role.destroy!
        AuditLog.record(action: "reviewer_role.removed", actor: current_user, target: role, conference: current_conference, request: request)
      end
      remove_non_submitted_assignments_without_review_access(role.user)

      redirect_to organizer_reviewers_path, notice: "#{role.role.humanize} removed."
    rescue OrganizerMembershipManager::SelfRemoval
      redirect_to organizer_reviewers_path, alert: "You cannot remove your own organizer access. Ask another organizer or owner to make this change."
    rescue OrganizerMembershipManager::LastOrganizer
      redirect_to organizer_reviewers_path, alert: "This is the last organizer-capable membership. Add another owner or organizer before removing it."
    rescue OrganizerMembershipManager::Unauthorized
      redirect_to root_path, alert: "Owner access is required."
    rescue ActiveRecord::RecordNotDestroyed => error
      redirect_to organizer_reviewers_path, alert: error.record.errors.full_messages.to_sentence
    end

    private

    def removable_role
      params.fetch(:role, "reviewer").presence_in(%w[reviewer organizer]) || "reviewer"
    end

    def remove_non_submitted_assignments_without_review_access(user)
      return if user.user_roles.where(conference: current_conference, role: ReviewPoolProvisioner::REVIEW_ROLES).exists?

      current_conference.reviewer_assignments.where(reviewer: user).where.not(status: "submitted").destroy_all
    end

    def membership_manager
      @membership_manager ||= OrganizerMembershipManager.new(conference: current_conference, actor: current_user, request: request)
    end

    def invitation_template
      current_conference.email_templates.find_or_create_by!(template_key: "reviewer_invitation") do |template|
        template.subject = "Review proposals for %{conference_name}"
        template.body = "You were invited to review proposals for %{conference_name}. Sign in: %{review_url}\n\nThis link expires at %{expires_at}."
      end
    end
  end
end
