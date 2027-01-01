require "test_helper"

class TalkDecisionEmailConfirmationTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    Conference.destroy_all
    @conference = Conference.create!(name: "Confirmation QA", slug: "confirmation-qa", timezone: "UTC")
    @conference.email_templates.create!(template_key: "login_link", subject: "Login", body: "%{login_url}")
    @organizer = sign_in_as("confirmation-organizer@example.com")
    @organizer.ensure_role!(:organizer, @conference)
    UserSession.last.elevate!
    @profile = User.create!(email: "confirmation-author@example.com").create_speaker_profile!(name: "QA Author", bio: "Bio", location: "Jakarta")
    @accepted = talk("Accepted talk", "accepted")
    @second = talk("Another accepted talk", "accepted")
    @protected = talk("Protected rejection", "rejected")
    @pending = talk("Undecided talk", "pending")
    @other_profile = User.create!(email: "confirmation-other@example.com").create_speaker_profile!(name: "Other QA Author", bio: "Bio", location: "Jakarta")
    @rejected = talk("Rejected talk", "rejected", @other_profile)
  end

  test "mixed preview is read only and final send keeps per-talk messages and distinct users" do
    ids = [ @accepted.id, @second.id, @protected.id, @pending.id, @rejected.id, @accepted.id ]
    assert_preview_read_only do
      preview(ids)
    end
    assert_select "h2", "3 emails to 2 unique users"
    assert_select "li", text: "Acceptance: 2 emails to 1 unique user."
    assert_select "li", text: "Rejection: 1 email to 1 unique user."
    assert_select "p", "2 talks skipped. 5 talks selected."
    assert_select "li", text: /Skipped: Author has an accepted submission/
    assert_select "li", text: /Skipped: Save a decision first/
    token = confirmation
    assert_enqueued_jobs 3, only: EmailDeliveryJob do
      send_confirmation(ids, token)
    end
    assert_redirected_to organizer_talk_decisions_path
    assert_equal 2, TalkInvitation.count
    assert_equal 2, EmailDelivery.where(template_key: "talk_accepted", recipient_email: @profile.user.email).count
    assert_equal 1, EmailDelivery.where(template_key: "talk_rejected", recipient_email: @other_profile.user.email).count
    assert_empty @protected.email_deliveries
    assert_empty @pending.email_deliveries
    assert EmailDelivery.where(template_key: %w[talk_accepted talk_rejected]).all? { |delivery| delivery.delivery_mode == "simulate" }
    assert_preview_read_only { send_confirmation(ids, token) }
    assert_response :unprocessable_entity
    assert_select "input[type='submit'][disabled]"
  end

  test "cancel empty selection and missing or forged confirmation queue nothing" do
    preview([ @accepted.id ])
    cancel = css_select("a").find { |link| link.text == "Cancel" }["href"]
    assert_no_enqueued_jobs(only: EmailDeliveryJob) do
      assert_no_difference([ "EmailDelivery.count", "TalkInvitation.count" ]) { get cancel }
    end
    assert_response :success
    assert_preview_read_only { preview([]) }
    assert_select "input[type='submit'][disabled]"
    assert_preview_read_only { send_confirmation([ @accepted.id ], nil) }
    assert_response :unprocessable_entity
    assert_preview_read_only { send_confirmation([ @accepted.id ], "forged") }
    assert_response :unprocessable_entity
  end

  test "decision email address selection and protection changes require fresh confirmation" do
    [ :decision, :email, :selection, :protection, :delivery, :withdrawal ].each do |change|
      @rejected.update_columns(decision: "rejected", status: "submitted")
      preview([ @rejected.id ])
      token = confirmation
      ids = [ @rejected.id ]
      case change
      when :decision then @rejected.decide!("accepted")
      when :email then @other_profile.user.update!(email: "changed-recipient@example.com")
      when :selection then ids << @accepted.id
      when :protection then @sibling = talk("New accepted sibling", "accepted", @other_profile)
      when :delivery then @delivery = TalkDecisionDeliveryService.send!(proposal: @rejected, decision: "rejected")
      when :withdrawal then @rejected.update_columns(status: "withdrawn")
      end
      assert_preview_read_only { send_confirmation(ids, token) }
      assert_response :unprocessable_entity
      assert_includes response.body, "Review the counts and confirm again"
      @sibling&.destroy!
      @sibling = nil
      @delivery&.destroy!
      @delivery = nil
    end
  end

  test "changed decision can send only after a second review" do
    preview([ @rejected.id ])
    token = confirmation
    @rejected.decide!("accepted")
    assert_preview_read_only { send_confirmation([ @rejected.id ], token) }
    assert_select "li", text: "Acceptance: 1 email to 1 unique user."
    assert_enqueued_jobs 1, only: EmailDeliveryJob do
      send_confirmation([ @rejected.id ], confirmation)
    end
    assert_equal "talk_accepted", EmailDelivery.last.template_key
  end

  test "duplicate pending sent and failed invitation exclusions do not create skipped records" do
    TalkDecisionDeliveryService.send!(proposal: @accepted, decision: "accepted")
    rejected_delivery = TalkDecisionDeliveryService.send!(proposal: @rejected, decision: "rejected")
    rejected_delivery.update_columns(status: "sent", sent_at: Time.current)
    invitation, = TalkInvitation.create_with_token!(proposal: @second)
    EmailDelivery.create!(conference: @conference, template_key: "talk_accepted", recipient_email: @profile.user.email,
      subject: "Failed", body_snapshot: "QA", delivery_mode: "simulate", status: "failed", deliverable: invitation)
    assert_preview_read_only { preview([ @accepted.id, @second.id, @rejected.id ]) }
    assert_select "h2", "0 emails to 0 unique users"
    assert_select "li", text: /Email is already pending or was sent/, count: 2
    assert_select "li", text: /Retry the failed acceptance email/, count: 1
    assert_select "input[type='submit'][disabled]"
  end

  test "filters and conference scope apply in both steps and filters cannot be changed after review" do
    format = @conference.session_formats.create!(name: "Talk", default_duration_minutes: 25)
    @accepted.update_columns(session_format_id: format.id)
    draft = talk("Draft", "accepted")
    draft.update_columns(status: "draft", session_format_id: format.id)
    foreign_conference = Conference.create!(name: "Other", slug: "confirmation-foreign", timezone: "UTC")
    foreign = foreign_conference.proposals.create!(speaker_profile: @profile, title: "Private foreign talk")
    foreign.update_columns(status: "submitted", decision: "accepted")
    ids = [ @accepted.id, @second.id, draft.id, foreign.id ]
    filters = { session_format_id: format.id.to_s, organizer_decision: "accepted" }
    preview(ids, filters)
    assert_select "h2", "1 email to 1 unique user"
    assert_not_includes response.body, "Private foreign talk"
    assert_select "a", text: "Cancel" do |links|
      assert_equal organizer_talk_decisions_path(filters), links.first["href"]
    end
    token = confirmation
    assert_preview_read_only { send_confirmation(ids, token, {}) }
    assert_response :unprocessable_entity
    assert_enqueued_jobs 1, only: EmailDeliveryJob do
      send_confirmation(ids, token, filters)
    end
    assert_redirected_to organizer_talk_decisions_path(filters)
    assert_equal 1, TalkInvitation.count
  end

  test "confirmation is bound to organizer and expires and routes require organizer authority" do
    preview([ @accepted.id ])
    token = confirmation
    travel 21.minutes do
      assert_preview_read_only { send_confirmation([ @accepted.id ], token) }
      assert_response :unprocessable_entity
    end
    other_organizer = sign_in_as("other-confirmation-organizer@example.com")
    other_organizer.ensure_role!(:organizer, @conference)
    UserSession.last.elevate!
    assert_preview_read_only { send_confirmation([ @accepted.id ], token) }
    assert_response :unprocessable_entity
    sign_in_as("confirmation-speaker@example.com")
    UserSession.last.elevate!
    assert_preview_read_only do
      preview([ @accepted.id ], {}, expect_success: false)
      assert_redirected_to root_path
      send_confirmation([ @accepted.id ], token)
      assert_redirected_to root_path
    end
  end

  test "author contention stops final send before any queue writes" do
    preview([ @accepted.id, @rejected.id ])
    token = confirmation
    TalkAuthorDispatchGate.synchronize(@rejected) do
      assert_preview_read_only { send_confirmation([ @accepted.id, @rejected.id ], token) }
    end
    assert_redirected_to organizer_talk_decisions_path
    assert_includes flash[:alert], "in progress for this author"
  end

  test "speaker responses use generic messages before either organizer decision" do
    %w[accepted rejected].each do |response|
      %w[accepted rejected].each do |decision|
        proposal = talk("Responded #{response} #{decision}", decision)
        invitation, = TalkInvitation.create_with_token!(proposal: proposal)
        invitation.create_speaker_response!(decision: response, responded_at: Time.current)
        assert_equal "generic", TalkDecisionDeliveryService.email_type(proposal.reload)
        preview([ proposal.id ])
        assert_select "li", text: /Generic: 1 email/
        assert_select "code", "talk_generic"
        token = confirmation
        assert_no_difference "TalkInvitation.count" do
          assert_enqueued_jobs 1, only: EmailDeliveryJob do
            send_confirmation([ proposal.id ], token)
          end
        end
        delivery = proposal.email_deliveries.sole
        assert_equal "talk_generic", delivery.template_key
        assert_equal proposal.speaker_profile.user.email, delivery.recipient_email
        delivery.update!(status: "failed")
        assert_raises(TalkDecisionDeliveryService::DuplicateDelivery) do
          TalkDecisionDeliveryService.send!(proposal: proposal, decision: decision)
        end
        retry_delivery = EmailDeliveryService.retry!(delivery)
        assert_equal delivery.body_snapshot, retry_delivery.body_snapshot
        assert_raises(EmailDeliveryService::DeliveryError) { EmailDeliveryService.retry!(delivery) }
      end
    end
  end

  test "template content and invitation responses invalidate reviewed messages" do
    get organizer_talk_decisions_path
    preview([ @accepted.id ])
    token = confirmation
    template = @conference.email_templates.find_by!(template_key: "talk_accepted")
    template.update!(subject: "Changed subject")
    assert_preview_read_only { send_confirmation([ @accepted.id ], token) }
    assert_response :unprocessable_entity
    assert_select "p", text: /Changed subject/
    token = confirmation
    invitation, = TalkInvitation.create_with_token!(proposal: @accepted)
    invitation.create_speaker_response!(decision: "rejected", responded_at: Time.current)
    assert_preview_read_only { send_confirmation([ @accepted.id ], token) }
    assert_response :unprocessable_entity
    assert_select "code", "talk_generic"
  end

  test "mixed generic acceptance and rejection preview matches queued content" do
    generic = talk("Responded talk", "accepted")
    invitation, = TalkInvitation.create_with_token!(proposal: generic)
    invitation.create_speaker_response!(decision: "accepted", responded_at: Time.current)
    ids = [ generic.id, @accepted.id, @rejected.id, @pending.id, @protected.id ]
    preview(ids)
    assert_select "h2", "3 emails to 2 unique users"
    %w[talk_generic talk_accepted talk_rejected].each { |key| assert_select "code", key }
    assert_enqueued_jobs 3, only: EmailDeliveryJob do
      send_confirmation(ids, confirmation)
    end
    assert_equal %w[talk_accepted talk_generic talk_rejected], EmailDelivery.where(template_key: %w[talk_generic talk_accepted talk_rejected]).pluck(:template_key).sort
  end

  test "decision buttons hide the saved action and retain the opposite action" do
    get organizer_talk_decisions_path
    assert_select "tr:has(input[value='#{@accepted.id}'])" do
      assert_select "button", text: "Accept", count: 0
      assert_select "button", text: "Reject", count: 1
      assert_select "button", text: "Send Email", count: 1
    end
    assert_select "tr:has(input[value='#{@rejected.id}'])" do
      assert_select "button", text: "Reject", count: 0
      assert_select "button", text: "Accept", count: 1
    end
    assert_select "fieldset legend", "Generic email"
    post organizer_test_email_talk_decisions_path, params: { decision: "generic" }
    assert_equal "talk_generic", EmailDelivery.last.template_key
    assert_equal @organizer.email, EmailDelivery.last.recipient_email
  end

  private

  def sign_in_as(email)
    post session_path, params: { email: email }
    get URI.parse(EmailDelivery.last.body_snapshot).request_uri
    follow_redirect!
    User.find_by!(email: email)
  end

  def talk(title, decision, profile = @profile)
    proposal = @conference.proposals.create!(speaker_profile: profile, title: title)
    proposal.update_columns(status: "submitted", decision: decision, submitted_at: Time.current)
    proposal
  end

  def preview(ids, filters = {}, expect_success: true)
    post organizer_preview_email_talk_decisions_path, params: filters.merge(proposal_ids: ids)
    assert_response :success if expect_success
  end

  def confirmation
    css_select("input[name='confirmation']").first["value"]
  end

  def send_confirmation(ids, token, filters = {})
    post organizer_bulk_send_email_talk_decisions_path, params: filters.merge(proposal_ids: ids, confirmation: token)
  end

  def assert_preview_read_only(&block)
    assert_no_enqueued_jobs(only: EmailDeliveryJob) do
      assert_no_difference [ "EmailDelivery.count", "TalkInvitation.count", "EmailTemplate.count", "AuditEvent.count" ], &block
    end
  end
end
