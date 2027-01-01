require "test_helper"

class SubmitterInvitationFlowTest < ActionDispatch::IntegrationTest
  setup do
    Conference.destroy_all
    @conference = Conference.create!(name: "Submitter invitations", slug: "submitter-invitations", timezone: "Asia/Jakarta", submission_notification_email: "submitter-notices@example.com")
    @speaker = User.create!(email: "invited-submitter@example.com")
    profile = @speaker.create_speaker_profile!(name: "Invited Submitter", bio: "Bio", location: "Jakarta")
    @proposal = @conference.proposals.create!(speaker_profile: profile, title: "My invited talk")
    @proposal.decide!("accepted")
    @delivery = TalkDecisionDeliveryService.send!(proposal: @proposal, decision: "accepted")
    @invitation = @delivery.deliverable
    @token = URI.parse(@delivery.variables_json.fetch("confirmation_url")).path.split("/").last
    sign_in(@speaker)
  end

  test "owner list and detail show pending actions only after invitation delivery" do
    get speaker_dashboard_path
    assert_select ".invitation-status", "invitation email pending"
    assert_select ".submitter-invitation form", count: 0
    assert_select ".invitation-deadline", count: 0
    get talk_invitation_path(@token)
    assert_response :not_found

    EmailDeliveryService.perform!(@delivery)
    [ speaker_dashboard_path, preview_speaker_proposal_path(@proposal) ].each do |path|
      assert_no_difference [ "TalkInvitationResponse.count", "EmailDelivery.count" ] do
        get path
        assert_response :success
      end
      assert_select ".invitation-status", "invitation pending"
      assert_select ".invitation-deadline", /Asia\/Jakarta/
      assert_select ".invitation-deadline time[datetime='#{@invitation.reload.expires_at.iso8601}']"
      assert_select ".submitter-invitation form[action='#{talk_invitation_path(@token)}'][method='post']", count: 2
      assert_select "button", "Accept invitation"
      assert_select "button", "Reject invitation"
      assert_select "form form", count: 0
    end
  end

  test "accepted and rejected responses appear on own list and detail and cannot be replayed" do
    EmailDeliveryService.perform!(@delivery)
    post talk_invitation_path(@token), params: { response: "rejected" }
    assert_response :see_other
    [ speaker_dashboard_path, preview_speaker_proposal_path(@proposal), talk_invitation_path(@token) ].each do |path|
      get path
      assert_response :success
      assert_match "invitation rejected", response.body
      assert_no_match ">Accept invitation<|>Reject invitation<", response.body
      assert_match /final/, response.body
    end
    assert_equal 1, EmailDelivery.where(conference: @conference, template_key: "organizer_invitation_response").count
    assert_no_difference [ "TalkInvitationResponse.count", "EmailDelivery.count" ] do
      post talk_invitation_path(@token), params: { response: "accepted" }
      assert_response :unprocessable_entity
    end

    # Further organizer mail uses the generic template and keeps the final response.
    assert_no_difference "TalkInvitation.count" do
      fresh_delivery = TalkDecisionDeliveryService.send!(proposal: @proposal, decision: "accepted")
      assert_equal "talk_generic", fresh_delivery.template_key
      EmailDeliveryService.perform!(fresh_delivery)
    end
    [ speaker_dashboard_path, preview_speaker_proposal_path(@proposal) ].each do |path|
      get path
      assert_select ".invitation-status", "invitation rejected"
      assert_select ".submitter-invitation form", count: 0
    end
  end

  test "expired and cancelled states have deadlines and no response actions" do
    EmailDeliveryService.perform!(@delivery)
    @invitation.update!(expires_at: 1.minute.ago)
    [ speaker_dashboard_path, preview_speaker_proposal_path(@proposal) ].each do |path|
      get path
      assert_select ".invitation-status", "invitation expired"
      assert_select ".invitation-deadline", /Response deadline/
      assert_select ".submitter-invitation form", count: 0
    end
    get talk_invitation_path(@token)
    assert_response :gone
    assert_select "h1", "invitation expired"
    assert_select ".invitation-panel form", count: 0
    assert_nil @invitation.reload.invalidated_at
    ExpireTalkInvitationsJob.perform_now
    assert_equal "rejected", @proposal.reload.decision
    assert_equal 0, TalkInvitationResponse.count

    @proposal.decide!("accepted")
    fresh = TalkDecisionDeliveryService.send!(proposal: @proposal, decision: "accepted")
    EmailDeliveryService.perform!(fresh)
    @proposal.decide!("rejected")
    get preview_speaker_proposal_path(@proposal)
    assert_select ".invitation-status", "invitation cancelled"
    assert_select ".submitter-invitation form", count: 0
  end

  test "unrelated submitters cannot read the talk, status, or secure response token" do
    EmailDeliveryService.perform!(@delivery)
    unrelated = User.create!(email: "unrelated-submitter@example.com")
    unrelated.create_speaker_profile!(name: "Other Submitter")
    sign_in(unrelated)
    get speaker_dashboard_path
    assert_response :success
    assert_no_match @proposal.title, response.body
    assert_no_match @token, response.body
    assert_select ".submitter-invitation", count: 0
    get preview_speaker_proposal_path(@proposal)
    assert_response :not_found
    post talk_invitation_path(@proposal.id), params: { response: "accepted" }
    assert_response :unprocessable_entity
    assert_nil @invitation.reload.speaker_response
    get talk_invitation_path("wrong-token")
    assert_response :not_found
  end

  test "an invalid saved link cannot expose a different invitation token on the owner page" do
    EmailDeliveryService.perform!(@delivery)
    @delivery.update!(variables_json: { "confirmation_url" => "https://example.test/talk_invitations/unrelated-token" })
    get preview_speaker_proposal_path(@proposal)
    assert_select ".invitation-status", "invitation pending"
    assert_select ".submitter-invitation form", count: 0
    assert_no_match "unrelated-token", response.body
    assert_match "secure response link in your invitation email", response.body
  end

  test "anonymous users cannot read owner pages but a valid delivered link holder can respond" do
    EmailDeliveryService.perform!(@delivery)
    delete session_path
    get preview_speaker_proposal_path(@proposal)
    assert_redirected_to new_session_path(return_to: preview_speaker_proposal_path(@proposal))
    get speaker_dashboard_path
    assert_redirected_to new_session_path(return_to: speaker_dashboard_path)
    get talk_invitation_path(@token)
    assert_response :success
    assert_select ".invitation-panel form", count: 2
    post talk_invitation_path(@token), params: { response: "accepted" }
    assert_response :see_other
    follow_redirect!
    assert_select "h1", "invitation accepted"
    assert_select "a", text: "Your proposals", count: 0
  end

  test "organizer decisions hide speaker mutation and preview controls but keep readable detail" do
    EmailDeliveryService.perform!(@delivery)
    post talk_invitation_path(@token), params: { response: "accepted" }
    @proposal.update_columns(status: "submitted")
    %w[accepted rejected].each do |decision|
      @proposal.decide!(decision)
      get speaker_dashboard_path
      assert_select ".proposal-list-row a", text: "Preview", count: 0
      assert_select ".proposal-list-row a", text: "Edit", count: 0
      assert_select ".proposal-list-row button", text: "Retract to Edit", count: 0
      assert_select ".proposal-list-row h3 a[href='#{preview_speaker_proposal_path(@proposal)}']", @proposal.title
      get preview_speaker_proposal_path(@proposal)
      assert_response :success
      assert_select "h1", @proposal.title
      assert_select "button", text: "Retract to Edit", count: 0
      assert_select "a", text: "Back to edit", count: 0
      assert_select "button", text: "Submit proposal", count: 0
      assert_select ".flash.alert", /organizer has #{decision}/
      assert_no_difference [ "EmailDelivery.count", "AuditEvent.where(action: 'proposal.updated').count", "AuditEvent.where(action: 'proposal.retracted_to_edit').count" ] do
        get edit_speaker_proposal_path(@proposal)
        assert_redirected_to preview_speaker_proposal_path(@proposal)
        patch speaker_proposal_path(@proposal), params: { proposal: { title: "Bypass edit" } }
        assert_redirected_to preview_speaker_proposal_path(@proposal)
        patch retract_speaker_proposal_path(@proposal)
        assert_redirected_to preview_speaker_proposal_path(@proposal)
        patch submit_speaker_proposal_path(@proposal)
        assert_redirected_to preview_speaker_proposal_path(@proposal)
      end
      assert_equal "My invited talk", @proposal.reload.title
      assert_equal "submitted", @proposal.status
    end
  end

  test "unrelated owners cannot edit or retract a decided proposal" do
    other = User.create!(email: "other-owner@example.com")
    sign_in(other)
    get edit_speaker_proposal_path(@proposal)
    assert_response :not_found
    patch speaker_proposal_path(@proposal), params: { proposal: { title: "Other edit" } }
    assert_response :not_found
    patch retract_speaker_proposal_path(@proposal)
    assert_response :not_found
    assert_equal "My invited talk", @proposal.reload.title
  end

  private

  def sign_in(user)
    raw_token, = LoginToken.issue!(email: user.email, ip: "127.0.0.1", user_agent: "integration test")
    get magic_link_path(raw_token)
    follow_redirect!
  end
end
