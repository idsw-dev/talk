class OrganizerMembershipManager
  class Error < StandardError; end
  class Unauthorized < Error; end
  class SelfRemoval < Error; end
  class LastOrganizer < Error; end
  class InvitationUnavailable < Error; end

  def initialize(conference:, actor:, request: nil)
    @conference = conference
    @actor = actor
    @request = request
  end

  def invite!(email:)
    authorize_organizer_manager!

    raw_token, invitation = PrivilegedInvitation.issue!(
      conference: conference,
      invited_by: actor,
      email: email,
      role: "organizer"
    )
    AuditLog.record(
      action: "privileged_invitation.issued",
      actor: actor,
      target: invitation,
      conference: conference,
      request: request,
      metadata: { role: "organizer" }
    )
    [ raw_token, invitation ]
  end

  def revoke_invitation!(invitation:)
    authorize_organizer_manager!
    raise InvitationUnavailable unless invitation.conference_id == conference.id && invitation.role == "organizer"

    invitation.with_lock do
      raise InvitationUnavailable if invitation.accepted_at? || invitation.revoked_at? || invitation.expires_at.past?

      invitation.update!(revoked_at: Time.current)
    end
    AuditLog.record(
      action: "privileged_invitation.revoked",
      actor: actor,
      target: invitation,
      conference: conference,
      request: request,
      metadata: { role: "organizer" }
    )
    invitation
  end

  def remove!(membership:)
    authorize_for_removal!(membership)
    raise ActiveRecord::RecordNotFound unless membership.conference_id == conference.id && membership.role.in?(%w[owner organizer])
    raise SelfRemoval if membership.user_id == actor.id

    revoked_api_keys = 0
    conference.with_lock do
      membership.lock!
      unless conference.user_roles.where(role: %w[owner organizer]).where.not(id: membership.id).exists?
        raise LastOrganizer
      end

      unless conference.user_roles.where(user_id: membership.user_id, role: %w[owner organizer]).where.not(id: membership.id).exists?
        revoked_api_keys = membership.user.api_keys.active
          .where(conference: conference, access_level: "organizer")
          .update_all(revoked_at: Time.current, updated_at: Time.current)
      end
      membership.destroy!
    end

    AuditLog.record(
      action: "privileged_role.removed",
      actor: actor,
      target: membership,
      conference: conference,
      request: request,
      metadata: { role: membership.role, user_id: membership.user_id, organizer_key_count: revoked_api_keys }
    )
    membership
  end

  private

  attr_reader :conference, :actor, :request

  def authorize_organizer_manager!
    return if actor && actor.user_roles.where(conference: conference, role: %w[owner organizer]).exists?

    raise Unauthorized
  end

  def authorize_for_removal!(membership)
    return authorize_organizer_manager! if membership.role == "organizer"

    raise Unauthorized unless actor&.role?(:owner, conference)
  end
end
