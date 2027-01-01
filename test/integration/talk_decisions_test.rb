require "test_helper"

class TalkDecisionsTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper
  setup do
    Conference.destroy_all
    @conference = Conference.create!(name: "IDSW Decisions", slug: "idsw-decisions", timezone: "Asia/Jakarta")
    @conference.email_templates.create!(template_key: "login_link", subject: "Login", body: "%{login_url}")
    @organizer = sign_in_as("decision-organizer@example.com")
    @organizer.ensure_role!(:organizer, @conference)
    UserSession.last.elevate!
    speaker = User.create!(email: "controlled-speaker@example.com")
    profile = speaker.create_speaker_profile!(name: "Controlled Speaker", bio: "Bio", location: "Jakarta")
    @proposal = @conference.proposals.create!(speaker_profile: profile, title: "A controlled talk")
    @proposal.update_columns(status: "submitted", submitted_at: Time.current)
  end

  test "organizer decisions are separate from acceptance delivery and test delivery is safe" do
    get organizer_talk_decisions_path
    assert_response :success
    assert_select "h1", "Talk decisions"

    post organizer_test_email_talk_decisions_path, params: { decision: "accepted" }
    test_delivery = EmailDelivery.last
    assert_equal @organizer.email, test_delivery.recipient_email
    assert_nil test_delivery.deliverable
    assert_equal "pending", @proposal.reload.decision
    assert_equal 0, @proposal.talk_invitations.count

    patch decide_organizer_talk_decision_path(@proposal), params: { decision: "accepted" }
    assert_equal "accepted", @proposal.reload.decision
    assert_equal 0, @proposal.talk_invitations.count

    post send_email_organizer_talk_decision_path(@proposal), params: { decision: "accepted" }
    delivery = EmailDelivery.last
    invitation = delivery.deliverable
    assert_instance_of TalkInvitation, invitation
    assert_nil invitation.delivered_at
    assert_nil invitation.expires_at

    EmailDeliveryService.perform!(delivery)
    assert invitation.reload.delivered_at
    assert_in_delta 2.days.from_now, invitation.expires_at, 2.seconds

    post send_email_organizer_talk_decision_path(@proposal), params: { decision: "accepted" }
    assert_equal "A accepted email is already pending or was sent", flash[:alert]
    assert_equal 1, @proposal.talk_invitations.count
  end

  test "failed acceptance can retry without consuming or replacing its token" do
    @proposal.decide!("accepted")
    invitation, = TalkInvitation.create_with_token!(proposal: @proposal)
    delivery = EmailDelivery.create!(conference: @conference, template_key: "talk_accepted", recipient_email: @proposal.speaker_profile.user.email, subject: "Acceptance", body_snapshot: "Controlled failure", delivery_mode: "simulate", status: "failed", failed_at: Time.current, error_message: "Controlled failure", deliverable: invitation)

    @conference.email_templates.create!(template_key: "talk_accepted", subject: "Acceptance", body: "%{confirmation_url}")
    post retry_organizer_email_delivery_path(delivery)
    retry_delivery = EmailDelivery.find_by!(retry_of: delivery)
    assert_equal invitation, retry_delivery.deliverable
    assert_equal delivery, retry_delivery.retry_of
    assert_nil invitation.reload.expires_at

    EmailDeliveryService.perform!(retry_delivery)
    assert invitation.reload.expires_at
  end

  test "confirmation and expiry are exclusive" do
    @proposal.decide!("accepted")
    invitation, token = TalkInvitation.create_with_token!(proposal: @proposal)
    invitation.mark_delivered!

    post talk_invitation_path(token), params: { response: "accepted" }
    assert_redirected_to talk_invitation_path(token)
    assert invitation.reload.confirmed_at
    follow_redirect!
    assert_response :success
    assert_select "h1", "invitation accepted"
    post talk_invitation_path(token), params: { response: "accepted" }
    assert_response :unprocessable_entity
    get talk_invitation_path("not-a-valid-token")
    assert_response :not_found
    invitation.update!(expires_at: 1.minute.ago)
    ExpireTalkInvitationsJob.perform_now
    assert_equal "accepted", @proposal.reload.decision

    second, second_token = TalkInvitation.create_with_token!(proposal: @proposal)
    second.mark_delivered!
    second.update!(expires_at: 1.minute.ago)
    post talk_invitation_path(second_token), params: { response: "accepted" }
    assert_response :unprocessable_entity
    assert_equal "rejected", @proposal.reload.decision
    assert second.reload.invalidated_at
    assert_nil second.confirmed_at
  end

  test "bulk decision and bulk send only act on selected talks" do
    second = @conference.proposals.create!(speaker_profile: @proposal.speaker_profile)
    second.update_columns(title: "Second controlled talk", status: "submitted", submitted_at: Time.current)

    post organizer_bulk_decide_talk_decisions_path, params: { proposal_ids: [ @proposal.id, second.id ], decision: "rejected" }
    assert_equal %w[rejected rejected], [ @proposal.reload.decision, second.reload.decision ]

    confirm_bulk_email({ proposal_ids: [ @proposal.id ], decision: "rejected" })
    assert_equal "1 emails queued. 0 talks skipped. 0 talks failed.", flash[:notice]
    assert_equal 1, EmailDelivery.where(conference: @conference, template_key: "talk_rejected").count
    assert_equal @proposal.speaker_profile.user.email, EmailDelivery.last.recipient_email
  end

  test "acceptance template must preserve the secure confirmation placeholder" do
    get organizer_talk_decisions_path
    template = @conference.email_templates.find_by!(template_key: "talk_accepted")

    patch organizer_update_templates_talk_decisions_path, params: {
      email_templates: {
        talk_accepted: { subject: "Accepted", body: "No secure link" },
        talk_rejected: { subject: "Rejected", body: "Thank you" }
      }
    }

    assert_includes template.reload.body, "%{confirmation_url}"
    assert_match /must include/, flash[:alert]
  end

  test "template updates are atomic when rejection validation fails" do
    get organizer_talk_decisions_path
    accepted = @conference.email_templates.find_by!(template_key: "talk_accepted")
    rejected = @conference.email_templates.find_by!(template_key: "talk_rejected")
    original_accepted = accepted.body
    original_rejected = rejected.body

    patch organizer_update_templates_talk_decisions_path, params: {
      email_templates: {
        talk_accepted: { subject: "New accepted", body: "New %{confirmation_url}" },
        talk_rejected: { subject: "New rejected", body: "" }
      }
    }

    assert_equal original_accepted, accepted.reload.body
    assert_equal original_rejected, rejected.reload.body
    assert_match /Body can't be blank/, flash[:alert]
    assert_not AuditEvent.where(action: "proposal.decision_email_templates_updated").exists?
  end

  test "bulk send records queued and failed items without aborting the selection" do
    second = @conference.proposals.create!(speaker_profile: @proposal.speaker_profile, title: "Failure talk")
    second.update_columns(status: "submitted", submitted_at: Time.current)
    @proposal.decide!("rejected")
    second.decide!("rejected")
    queued_delivery = EmailDelivery.create!(conference: @conference, template_key: "talk_rejected", recipient_email: @proposal.speaker_profile.user.email, subject: "Queued", body_snapshot: "Queued", delivery_mode: "simulate")

    original_send = TalkDecisionDeliveryService.method(:send!)
    TalkDecisionDeliveryService.define_singleton_method(:send!) do |proposal:, decision:|
      raise ActiveRecord::RecordInvalid, proposal if proposal == second

      queued_delivery
    end
    begin
      confirm_bulk_email({ proposal_ids: [ @proposal.id, second.id ], decision: "rejected" })
    ensure
      TalkDecisionDeliveryService.define_singleton_method(:send!, original_send)
    end

    assert_equal "1 emails queued. 0 talks skipped. 1 talks failed. Failed: Failure talk.", flash[:notice]
    assert AuditEvent.where(action: "proposal.decision_email_queued", target_id: queued_delivery.id).exists?
    assert AuditEvent.where(action: "proposal.decision_email_failed", target_id: second.id).exists?
  end

  test "speaker rejection is final and visible without changing the organizer decision" do
    @conference.update!(submission_notification_email: "response-organizer@example.com")
    @proposal.decide!("accepted")
    invitation, token = TalkInvitation.create_with_token!(proposal: @proposal)
    invitation.mark_delivered!
    assert_no_difference [ "TalkInvitationResponse.count", "EmailDelivery.count" ] do
      get talk_invitation_path(token), params: { response: "rejected" }, headers: { "Sec-Purpose" => "prefetch" }
      assert_response :success
    end
    assert_select "form[action='#{talk_invitation_path(token)}'][method='post']", count: 2
    assert_select "button", "Reject invitation"

    assert_difference "EmailDelivery.where(template_key: 'organizer_invitation_response').count", 1 do
      post talk_invitation_path(token), params: { response: "rejected" }
    end
    follow_redirect!
    assert_select "h1", "invitation rejected"
    assert_select ".invitation-panel button", count: 0
    assert_equal "accepted", @proposal.reload.decision
    assert_nil invitation.reload.confirmed_at
    assert_equal "response-organizer@example.com", EmailDelivery.last.recipient_email

    %w[rejected accepted].each do |response|
      assert_no_difference [ "TalkInvitationResponse.count", "EmailDelivery.count" ] do
        post talk_invitation_path(token), params: { response: response }
        assert_response :unprocessable_entity
      end
    end
    get organizer_talk_decisions_path
    assert_select ".speaker-response strong", "invitation rejected"
    assert_select "form form", count: 0
    assert_select "input[name='proposal_ids[]'][form='bulk-talk-decisions']"
    get organizer_proposal_path(@proposal)
    assert_select "p", /Speaker response: invitation rejected/
  end

  test "GET does not apply expiry and POST requires an explicit valid response" do
    @proposal.decide!("accepted")
    invitation, token = TalkInvitation.create_with_token!(proposal: @proposal)
    invitation.mark_delivered!
    invitation.update!(expires_at: Time.current)
    get talk_invitation_path(token)
    assert_response :gone
    assert_nil invitation.reload.invalidated_at
    assert_equal "accepted", @proposal.reload.decision
    [ nil, "maybe" ].each do |value|
      post talk_invitation_path(token), params: { response: value }
      assert_response :bad_request
      assert_nil invitation.reload.invalidated_at
    end
    post talk_invitation_path(token), params: { response: "rejected" }
    assert_response :unprocessable_entity
    assert_equal "rejected", @proposal.reload.decision
    assert_nil invitation.speaker_response
  end

  test "speaker response rejects a POST without a CSRF token" do
    @proposal.decide!("accepted")
    invitation, token = TalkInvitation.create_with_token!(proposal: @proposal)
    invitation.mark_delivered!
    original = ActionController::Base.allow_forgery_protection
    ActionController::Base.allow_forgery_protection = true
    begin
      post talk_invitation_path(token), params: { response: "rejected" }
      assert_response :unprocessable_entity
      assert_nil invitation.reload.speaker_response
    ensure
      ActionController::Base.allow_forgery_protection = original
    end
  end

  test "type and organizer decision filters combine and keep conference scope" do
    talk = @conference.session_formats.create!(name: "Talk", default_duration_minutes: 25)
    workshop = @conference.session_formats.create!(name: "Workshop", default_duration_minutes: 90, active: false)
    @proposal.update_columns(session_format_id: talk.id, decision: "accepted")
    second = @conference.proposals.create!(speaker_profile: @proposal.speaker_profile, title: "Rejected workshop", session_format: workshop)
    second.update_columns(status: "submitted", decision: "rejected")
    third = @conference.proposals.create!(speaker_profile: @proposal.speaker_profile, title: "Pending talk", session_format: talk)
    third.update_columns(status: "submitted")
    draft = @conference.proposals.create!(speaker_profile: @proposal.speaker_profile, title: "Draft talk", session_format: talk)
    other = Conference.create!(name: "Other", slug: "other-decisions", timezone: "Asia/Jakarta")
    foreign = other.proposals.create!(speaker_profile: @proposal.speaker_profile, title: "Other conference talk")
    foreign.update_columns(status: "submitted", decision: "accepted")

    get organizer_talk_decisions_path, params: { session_format_id: talk.id.to_s, organizer_decision: "accepted" }
    assert_response :success
    assert_select ".decision-talk > a", text: @proposal.title, count: 1
    [ second, third, draft, foreign ].each { |proposal| assert_select ".decision-talk > a", text: proposal.title, count: 0 }
    assert_select "select[name='session_format_id'] option[value='#{workshop.id}']", count: 0
    assert_select "select[name='organizer_decision'] option[selected][value='accepted']"
    assert_select "a[href='#{organizer_proposal_path(@proposal, session_format_id: talk.id, organizer_decision: "accepted", from: "talk_decisions")}']"
    get organizer_proposal_path(@proposal), params: { session_format_id: talk.id.to_s, organizer_decision: "accepted", from: "talk_decisions" }
    assert_select "a[href='#{organizer_talk_decisions_path(session_format_id: talk.id, organizer_decision: "accepted")}']", text: "Back to talk decisions"

    get organizer_talk_decisions_path, params: { session_format_id: workshop.id.to_s, organizer_decision: "accepted" }
    assert_response :bad_request
    get organizer_talk_decisions_path, params: { organizer_decision: "pending" }
    assert_select ".decision-talk > a", text: third.title, count: 1
    assert_select ".decision-talk > a", count: 1
    get organizer_talk_decisions_path, params: { organizer_decision: "", session_format_id: "" }
    assert_select ".decision-talk > a", count: 3
  end

  test "available formats match submission and accepted talks sort first with safe legacy labels" do
    talk = @conference.session_formats.create!(name: "Talk", default_duration_minutes: 30, position: 1)
    lightning = @conference.session_formats.create!(name: "Lightning Talk", default_duration_minutes: 7, position: 2)
    workshop = @conference.session_formats.create!(name: "Workshop", default_duration_minutes: 90, active: false)
    panel = @conference.session_formats.create!(name: "Panel", default_duration_minutes: 45, active: false)
    other = Conference.create!(name: "Other types", slug: "other-types", timezone: "Asia/Jakarta")
    foreign = other.session_formats.create!(name: "Foreign type", default_duration_minutes: 15)
    @proposal.update_columns(title: "A pending talk", session_format_id: talk.id)
    talks = [ [ "Z accepted lightning", lightning, "accepted" ], [ "B accepted talk", talk, "accepted" ],
      [ "C old workshop", workshop, "rejected" ], [ "D legacy without type", nil, "pending" ] ].map do |title, format, decision|
      proposal = @conference.proposals.create!(speaker_profile: @proposal.speaker_profile, title: title, session_format: format)
      proposal.update_columns(status: "submitted", decision: decision)
      proposal
    end
    get organizer_talk_decisions_path
    assert_response :success
    assert_select "#session_format_id option" do |options|
      assert_equal [ "", talk.id.to_s, lightning.id.to_s ], options.map { |option| option["value"] }
    end
    assert_select ".decision-talk > a" do |links|
      assert_equal [ talks[1].title, talks[0].title, @proposal.title, talks[2].title, talks[3].title ], links.map(&:text)
    end
    assert_select "tr", text: /C old workshop/ do
      assert_select ".decision-talk-type", text: "Talk type: Workshop (90 minutes)"
    end
    assert_select "tr", text: /D legacy without type/ do
      assert_select ".decision-talk-type", text: "Talk type: Not specified"
    end
    [ workshop, panel, foreign ].each do |format|
      get organizer_talk_decisions_path, params: { session_format_id: format.id.to_s }
      assert_response :bad_request
      assert_no_difference "EmailDelivery.count" do
        post organizer_bulk_send_email_talk_decisions_path, params: { session_format_id: format.id.to_s, proposal_ids: talks.map(&:id), decision: "accepted" }
        assert_response :bad_request
      end
      post organizer_bulk_decide_talk_decisions_path, params: { session_format_id: format.id.to_s, proposal_ids: talks.map(&:id), decision: "rejected" }
      assert_response :bad_request
      assert_equal "accepted", talks[0].reload.decision
    end
    get organizer_talk_decisions_path, params: { session_format_id: lightning.id.to_s, organizer_decision: "accepted" }
    assert_select ".decision-talk > a", text: talks[0].title, count: 1
    assert_select ".decision-talk > a", count: 1
  end

  test "invalid and foreign filters reject reads and writes before changes" do
    other = Conference.create!(name: "Other", slug: "other-filter", timezone: "Asia/Jakarta")
    foreign = other.session_formats.create!(name: "Foreign", default_duration_minutes: 20)
    [ { organizer_decision: "invitation accepted" }, { organizer_decision: [ "accepted" ] },
      { session_format_id: foreign.id.to_s }, { session_format_id: "12junk" }, { session_format_id: [ "1" ] } ].each do |filters|
      get organizer_talk_decisions_path, params: filters
      assert_response :bad_request
      assert_no_difference "EmailDelivery.count" do
        post organizer_bulk_decide_talk_decisions_path, params: filters.merge(proposal_ids: [ @proposal.id ], decision: "accepted")
        assert_response :bad_request
        assert_equal "pending", @proposal.reload.decision
      end
    end
  end

  test "bulk actions exclude hidden, draft, and foreign talks and preserve filters" do
    format = @conference.session_formats.create!(name: "Talk", default_duration_minutes: 25)
    @proposal.update_columns(session_format_id: format.id)
    hidden = @conference.proposals.create!(speaker_profile: @proposal.speaker_profile, title: "Hidden")
    hidden.update_columns(status: "submitted")
    draft = @conference.proposals.create!(speaker_profile: @proposal.speaker_profile, title: "Draft", session_format: format)
    other = Conference.create!(name: "Other", slug: "other-bulk", timezone: "Asia/Jakarta")
    foreign = other.proposals.create!(speaker_profile: @proposal.speaker_profile, title: "Foreign")
    foreign.update_columns(status: "submitted", session_format_id: format.id)
    filters = { session_format_id: format.id.to_s, organizer_decision: "pending" }
    post organizer_bulk_decide_talk_decisions_path, params: filters.merge(proposal_ids: [ @proposal.id, hidden.id, draft.id, foreign.id ], decision: "rejected")
    assert_redirected_to organizer_talk_decisions_path(filters)
    assert_equal "rejected", @proposal.reload.decision
    [ hidden, draft, foreign ].each { |proposal| assert_equal "pending", proposal.reload.decision }
    filters[:organizer_decision] = "rejected"
    assert_difference "EmailDelivery.count", 1 do
      confirm_bulk_email filters.merge(proposal_ids: [ @proposal.id, hidden.id, draft.id, foreign.id ], decision: "rejected")
    end
    assert_redirected_to organizer_talk_decisions_path(filters)
    assert_no_difference "EmailDelivery.count" do
      confirm_bulk_email filters.merge(decision: "rejected")
    end
    patch decide_organizer_talk_decision_path(@proposal), params: filters.merge(decision: "accepted")
    assert_redirected_to organizer_talk_decisions_path(filters)
  end

  test "filters survive individual mail and message settings actions including failures" do
    filters = { organizer_decision: "rejected" }
    @proposal.decide!("rejected")
    post send_email_organizer_talk_decision_path(@proposal), params: filters.merge(decision: "rejected")
    assert_redirected_to organizer_talk_decisions_path(filters)
    post send_email_organizer_talk_decision_path(@proposal), params: filters.merge(decision: "rejected")
    assert_redirected_to organizer_talk_decisions_path(filters)
    post organizer_test_email_talk_decisions_path, params: filters.merge(decision: "rejected")
    assert_redirected_to organizer_talk_decisions_path(filters)
    patch organizer_update_templates_talk_decisions_path, params: filters.merge(email_templates: {
      talk_accepted: { subject: "Accepted", body: "Respond: %{confirmation_url}" },
      talk_rejected: { subject: "Rejected", body: "Thank you" }
    })
    assert_redirected_to organizer_talk_decisions_path(filters)
    patch organizer_update_templates_talk_decisions_path, params: filters.merge(email_templates: {
      talk_accepted: { subject: "Accepted", body: "No response link" },
      talk_rejected: { subject: "Rejected", body: "Thank you" }
    })
    assert_redirected_to organizer_talk_decisions_path(filters)
  end

  test "Talk Decisions navigation is limited to organizer roles" do
    get speaker_dashboard_path
    assert_select ".app-nav a[href='#{organizer_talk_decisions_path}']", "Talk Decisions"
    %w[speaker reviewer program_lead].each do |role|
      member = sign_in_as("nav-#{role}@example.com")
      member.ensure_role!(role, @conference) unless role == "speaker"
      UserSession.last.elevate!
      get speaker_dashboard_path
      assert_select ".app-nav a[href='#{organizer_talk_decisions_path}']", count: 0
      get organizer_talk_decisions_path
      assert_redirected_to root_path
    end
    owner = sign_in_as("nav-owner@example.com")
    owner.ensure_role!(:owner, @conference)
    UserSession.last.elevate!
    get speaker_dashboard_path
    %w[.desktop-nav .nav-menu].each do |navigation|
      assert_select "#{navigation} a[href='#{organizer_talk_decisions_path}']", count: 1
    end
    delete session_path
    get root_path
    assert_select ".app-nav a[href='#{organizer_talk_decisions_path}']", count: 0
  end

  test "individual protected rejection reports a skip and keeps accepted links outside active filters" do
    accepted = accepted_sibling
    @proposal.decide!("rejected")
    filters = { organizer_decision: "rejected" }
    assert_no_enqueued_jobs(only: EmailDeliveryJob) do
      post send_email_organizer_talk_decision_path(@proposal), params: filters.merge(decision: "rejected")
    end
    assert_redirected_to organizer_talk_decisions_path(filters)
    assert_includes flash[:notice], "1 skipped because author has accepted submission"
    assert_equal "rejected", @proposal.reload.decision
    assert EmailDelivery.last.skipped?
    follow_redirect!
    assert_select ".decision-talk", count: 1
    assert_select ".accepted-author-note", text: /This author has an accepted submission/
    assert_select ".accepted-author-note a", text: accepted.title do |links|
      assert_equal organizer_proposal_path(accepted, **filters, from: "talk_decisions"), links.first["href"]
    end
    get organizer_proposal_path(@proposal)
    assert_select ".accepted-author-note a", accepted.title
    get organizer_email_deliveries_path(status: "skipped")
    assert_select ".pill", text: "skipped"
    assert_select ".accepted-author-note a", accepted.title
    assert_select "button", text: "Retry", count: 0
  end

  test "bulk rejection counts protected, queued, duplicate, and wrong-decision items" do
    accepted_sibling
    @proposal.decide!("rejected")
    other = User.create!(email: "bulk-other@example.com").create_speaker_profile!(name: "Controlled Speaker", bio: "Bio", location: "Jakarta")
    eligible = @conference.proposals.create!(speaker_profile: other, title: "Eligible rejected talk")
    eligible.update_columns(status: "submitted", decision: "rejected")
    duplicate = @conference.proposals.create!(speaker_profile: other, title: "Already queued talk")
    duplicate.update_columns(status: "submitted", decision: "rejected")
    TalkDecisionDeliveryService.send!(proposal: duplicate, decision: "rejected")
    pending = @conference.proposals.create!(speaker_profile: other, title: "Pending talk")
    pending.update_columns(status: "submitted")
    ids = [ @proposal.id, eligible.id, duplicate.id, pending.id ]
    assert_enqueued_jobs 1, only: EmailDeliveryJob do
      confirm_bulk_email({ proposal_ids: ids, decision: "rejected" })
    end
    assert_equal "1 emails queued. 3 talks skipped. 0 talks failed.", flash[:notice]
    assert_empty @proposal.email_deliveries
    assert_equal "pending", eligible.email_deliveries.sole.status
    assert_empty pending.email_deliveries
  end

  test "outbox reports pending protection and manual retry changes it to skipped" do
    @proposal.decide!("rejected")
    delivery = TalkDecisionDeliveryService.send!(proposal: @proposal, decision: "rejected")
    accepted = accepted_sibling
    get organizer_email_deliveries_path(status: "pending")
    assert_select "td[data-label='Status']", text: /Pending check: rejection email will be skipped before dispatch/
    assert_select ".accepted-author-note a", accepted.title
    delivery.update!(status: "failed", failed_at: Time.current, error_message: "Captured failure")
    assert_no_enqueued_jobs(only: EmailDeliveryJob) { post retry_organizer_email_delivery_path(delivery) }
    assert_redirected_to organizer_email_deliveries_path(status: "skipped")
    assert_includes flash[:notice], "Email retry skipped"
    assert delivery.reload.skipped?
  end

  test "outbox preserves skipped reason when the accepted link is missing or foreign" do
    accepted = accepted_sibling
    @proposal.decide!("rejected")
    delivery = TalkDecisionDeliveryService.send!(proposal: @proposal, decision: "rejected")
    id = accepted.id
    accepted.destroy!
    foreign = Conference.create!(name: "Secret event", slug: "secret-event", timezone: "UTC")
    foreign_talk = foreign.proposals.create!(speaker_profile: @proposal.speaker_profile, title: "Secret accepted title")
    delivery.update!(metadata_json: delivery.metadata_json.merge("accepted_proposal_ids" => [ id, foreign_talk.id ]))
    get organizer_email_deliveries_path(status: "skipped")
    assert_select ".accepted-author-note", text: /Accepted talk ##{id} is no longer available/
    assert_select ".accepted-author-note a", count: 0
    assert_no_match /Secret accepted title/, response.body
  end

  test "protected rejection, retry, and organizer test remain organizer-only" do
    accepted_sibling
    @proposal.decide!("rejected")
    delivery = TalkDecisionDeliveryService.send!(proposal: @proposal, decision: "rejected")
    sign_in_as("unprivileged-speaker@example.com")
    UserSession.last.elevate!
    assert_no_difference "EmailDelivery.count" do
      post send_email_organizer_talk_decision_path(@proposal), params: { decision: "rejected" }
      assert_redirected_to root_path
      post organizer_bulk_send_email_talk_decisions_path, params: { proposal_ids: [ @proposal.id ], decision: "rejected" }
      assert_redirected_to root_path
      post organizer_test_email_talk_decisions_path, params: { decision: "rejected" }
      assert_redirected_to root_path
      post retry_organizer_email_delivery_path(delivery)
      assert_redirected_to root_path
    end
    get organizer_email_deliveries_path
    assert_redirected_to root_path
    get organizer_proposal_path(@proposal)
    assert_redirected_to root_path
  end

  test "individual and bulk decision results report author dispatch contention" do
    other_user = User.create!(email: "busy-unrelated@example.com")
    profile = other_user.create_speaker_profile!(name: "Unrelated", bio: "Bio", location: "Jakarta")
    unrelated = @conference.proposals.create!(speaker_profile: profile, title: "Unrelated talk")
    unrelated.update_columns(status: "submitted")
    TalkAuthorDispatchGate.synchronize(@proposal) do
      patch decide_organizer_talk_decision_path(@proposal), params: { decision: "accepted" }
      assert_includes flash[:alert], "in progress for this author"
      assert_equal "pending", @proposal.reload.decision
      post organizer_bulk_decide_talk_decisions_path, params: { proposal_ids: [ @proposal.id, unrelated.id ], decision: "accepted" }
      assert_includes flash[:notice], "Decision saved for 1 talks. 1 talks could not be saved"
      assert_equal "pending", @proposal.reload.decision
      assert_equal "accepted", unrelated.reload.decision
    end
    patch decide_organizer_talk_decision_path(@proposal), params: { decision: "accepted" }
    assert_equal "accepted", @proposal.reload.decision
  end

  test "pending provider receipt is shown as recoverable sent history with no protection claim" do
    @proposal.decide!("rejected")
    delivery = TalkDecisionDeliveryService.send!(proposal: @proposal, decision: "rejected")
    delivery.update!(provider_accepted_at: Time.current, provider_message_id: "captured-receipt")
    accepted_sibling
    get organizer_email_deliveries_path(status: "pending")
    assert_select "td[data-label='Status']", text: /Sent status will be restored without another send/
    assert_select ".accepted-author-note", count: 0
  end

  private

  def confirm_bulk_email(parameters)
    post organizer_preview_email_talk_decisions_path, params: parameters
    assert_response :success
    token = css_select("input[name='confirmation']").first["value"]
    post organizer_bulk_send_email_talk_decisions_path, params: parameters.merge(confirmation: token)
  end


  def accepted_sibling
    talk = @conference.proposals.create!(speaker_profile: @proposal.speaker_profile, title: "Organizer accepted sibling")
    talk.update_columns(status: "submitted")
    talk.decide!("accepted")
    talk
  end


  def sign_in_as(email)
    post session_path, params: { email: email }
    get URI.parse(EmailDelivery.last.body_snapshot).request_uri
    follow_redirect!
    User.find_by!(email: email)
  end
end
