require "test_helper"

class OrganizerMembershipManagerTest < ActiveSupport::TestCase
  setup do
    @conference = Conference.create!(name: "Organizer Conf", slug: "organizer-conf-#{SecureRandom.hex(4)}", timezone: "Asia/Jakarta")
    @owner = User.create!(email: "owner-#{SecureRandom.hex(4)}@example.com")
    @owner.ensure_role!(:owner, @conference)
    @organizer = User.create!(email: "organizer-#{SecureRandom.hex(4)}@example.com")
    @membership = @organizer.ensure_role!(:organizer, @conference)
    @manager = OrganizerMembershipManager.new(conference: @conference, actor: @owner)
  end

  test "removal preserves the user and authored history while revoking organizer API keys" do
    @organizer.ensure_role!(:speaker, @conference)
    profile = @organizer.ensure_speaker_profile!
    proposal = @conference.proposals.create!(speaker_profile: profile, title: "Historical proposal")
    proposal.update_columns(status: "submitted", submitted_at: Time.current)
    rubric = build_rubric
    assignment = @conference.reviewer_assignments.find_by!(proposal: proposal, reviewer: @organizer)
    review = assignment.create_review!(private_notes: "Historical review")
    comment = @conference.proposal_review_comments.create!(proposal: proposal, author: @organizer, body: "Historical comment")
    invitation = PrivilegedInvitation.create!(conference: @conference, invited_by: @owner, user: @organizer, email: @organizer.email, role: "organizer", token_digest: SecureRandom.hex(32), expires_at: 1.day.from_now, accepted_at: Time.current)
    _raw_token, api_key = ApiKey.issue!(user: @organizer, conference: @conference, access_level: "organizer", name: "Organizer key")
    session = UserSession.start!(user: @organizer, ip_address: "127.0.0.1", user_agent: "Test")

    @manager.remove!(membership: @membership)

    assert User.exists?(@organizer.id)
    assert_not @organizer.role?(:organizer, @conference)
    assert @organizer.role?(:speaker, @conference)
    assert Proposal.exists?(proposal.id)
    assert ReviewerAssignment.exists?(assignment.id)
    assert Review.exists?(review.id)
    assert ProposalReviewComment.exists?(comment.id)
    assert PrivilegedInvitation.exists?(invitation.id)
    assert api_key.reload.revoked_at
    assert session.reload.active?, "ordinary account sessions remain usable but no longer authorize organizer access"
    audit = AuditEvent.where(action: "privileged_role.removed", target_type: "UserRole", target_id: @membership.id).last
    assert_equal 1, audit.metadata_json["organizer_key_count"]
  end

  test "self-removal is rejected below the controller" do
    own_membership = @owner.ensure_role!(:organizer, @conference)
    manager = OrganizerMembershipManager.new(conference: @conference, actor: @owner)

    assert_raises(OrganizerMembershipManager::SelfRemoval) { manager.remove!(membership: own_membership) }
    assert own_membership.reload
  end

  test "unprivileged user cannot invite revoke or remove organizers" do
    outsider = User.create!(email: "outsider-#{SecureRandom.hex(4)}@example.com")
    manager = OrganizerMembershipManager.new(conference: @conference, actor: outsider)
    invitation = PrivilegedInvitation.create!(conference: @conference, invited_by: @owner, email: "pending-#{SecureRandom.hex(4)}@example.com", role: "organizer", token_digest: SecureRandom.hex(32), expires_at: 1.day.from_now)

    assert_raises(OrganizerMembershipManager::Unauthorized) { manager.invite!(email: "new@example.com") }
    assert_raises(OrganizerMembershipManager::Unauthorized) { manager.revoke_invitation!(invitation: invitation) }
    assert_raises(OrganizerMembershipManager::Unauthorized) { manager.remove!(membership: @membership) }
    assert_nil invitation.reload.revoked_at
    assert @membership.reload
  end

  test "organizers can manage organizer access but cannot remove owners" do
    peer = User.create!(email: "peer-organizer-#{SecureRandom.hex(4)}@example.com")
    peer.ensure_role!(:organizer, @conference)
    manager = OrganizerMembershipManager.new(conference: @conference, actor: peer)

    _raw_token, invitation = manager.invite!(email: "new-peer@example.com")
    manager.revoke_invitation!(invitation: invitation)
    manager.remove!(membership: @membership)

    assert invitation.reload.revoked_at
    assert_not @organizer.role?(:organizer, @conference)
    owner_membership = @owner.user_roles.find_by!(conference: @conference, role: "owner")
    assert_raises(OrganizerMembershipManager::Unauthorized) { manager.remove!(membership: owner_membership) }
    assert owner_membership.reload
  end

  test "last organizer-capable membership cannot be destroyed directly" do
    @membership.destroy!
    owner_role = @owner.user_roles.find_by!(conference: @conference, role: "owner")

    assert_raises(ActiveRecord::RecordNotDestroyed) { owner_role.destroy! }
    assert_includes owner_role.errors.full_messages, "The last owner cannot be removed or demoted"
    assert @owner.role?(:owner, @conference)
  end

  test "organizer invitations are issued and revoked with audit events" do
    raw_token, invitation = @manager.invite!(email: "invited@example.com")

    assert raw_token.present?
    assert_equal "organizer", invitation.role
    assert AuditEvent.where(action: "privileged_invitation.issued", target_id: invitation.id).exists?

    @manager.revoke_invitation!(invitation: invitation)

    assert invitation.reload.revoked_at
    assert AuditEvent.where(action: "privileged_invitation.revoked", target_id: invitation.id).exists?
  end

  private

  def build_rubric
    rubric = @conference.rubrics.build(name: "Review rubric")
    rubric.rubric_criteria.build(name: "Clarity", position: 0)
    rubric.rubric_levels.build(label: "Strong", score: 4, position: 0)
    rubric.rubric_levels.build(label: "Weak", score: 1, position: 1)
    rubric.save!
    rubric
  end
end
