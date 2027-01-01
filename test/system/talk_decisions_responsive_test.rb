require "application_system_test_case"

class TalkDecisionsResponsiveTest < ApplicationSystemTestCase
  setup do
    Conference.destroy_all
    @conference = Conference.create!(name: "IDSW Talk QA", slug: "idsw-talk-qa", timezone: "Asia/Jakarta", submission_notification_email: "qa-notifications@example.com")
    @conference.email_templates.create!(template_key: "login_link", subject: "Login", body: "%{login_url}")
    @organizer = User.create!(email: "talk-qa-organizer@example.com")
    @organizer.ensure_role!(:organizer, @conference)
    speaker = User.create!(email: "talk-qa-speaker@example.com")
    profile = speaker.create_speaker_profile!(name: "Talk QA Speaker", bio: "Bio", location: "Jakarta")
    @proposal = @conference.proposals.create!(speaker_profile: profile, title: "Reliable decisions and clear speaker responses")
    @proposal.update_columns(status: "submitted", submitted_at: Time.current)
    @second = @conference.proposals.create!(speaker_profile: profile, title: "Building software with controlled mail and safe retries")
    @second.update_columns(status: "submitted", submitted_at: Time.current)
    raw_token, = LoginToken.issue!(email: @organizer.email, ip: "127.0.0.1", user_agent: "system test")
    visit magic_link_path(raw_token)
    UserSession.last.elevate!
    @original_csrf = ActionController::Base.allow_forgery_protection
    ActionController::Base.allow_forgery_protection = true
  end

  teardown do
    ActionController::Base.allow_forgery_protection = @original_csrf
    page.driver.browser.execute_cdp("Emulation.clearDeviceMetricsOverride")
  end

  test "desktop decisions, settings, and acceptance use separate forms and captured mail" do
    set_viewport(1440, 1000)
    visit organizer_talk_decisions_path
    assert_text "Save decisions before you send email"
    assert_selector "form form", count: 0
    assert_selector "button[formaction*='preview_email']", count: 1
    assert_no_overflow
    save_evidence("talk-decisions-desktop.png")

    find("summary", text: "Message settings").click
    fill_in "email_templates_talk_accepted_subject", with: "QA accepted: %{proposal_title}"
    click_button "Save message settings"
    assert_text "Decision email messages saved"
    find("summary", text: "Message settings").click
    save_evidence("talk-decisions-settings-desktop.png")
    click_button "Send acceptance test"
    assert_text "No speaker was contacted"
    assert_equal @organizer.email, EmailDelivery.last.recipient_email
    assert_equal 0, TalkInvitation.count

    within("tr", text: @proposal.title) { click_button "Accept", exact: true }
    assert_text "Decision saved for"
    assert_equal "accepted", @proposal.reload.decision
    assert_equal "pending", @second.reload.decision
    assert_equal 0, TalkInvitation.count
    within("tr", text: @proposal.title) { click_button "Send Email", exact: true }
    assert_text "Email queued for"
    token = captured_invitation_token(@proposal)
    visit talk_invitation_path(token)
    assert_button "Reject invitation"
    save_evidence("speaker-choice-desktop.png")
    click_button "Confirm participation"
    assert_text "invitation accepted"
    assert_no_button "Confirm participation"
    deliver_captured_notification("invitation accepted")
    save_evidence("speaker-accepted-desktop.png")
    visit organizer_talk_decisions_path
    within("tr", text: @proposal.title) { assert_text "invitation accepted" }
    assert_equal @proposal.title, first(".decision-talk > a").text
    save_evidence("talk-decisions-response-desktop.png")
  end

  test "mobile selection, delivery, and rejection preserve the organizer decision" do
    set_viewport(390, 844)
    visit organizer_talk_decisions_path
    find("input[aria-label='Select #{@second.title}']").check
    click_button "Accept selected"
    assert_text "Decision saved for 1 talks"
    assert_equal "pending", @proposal.reload.decision
    assert_equal "accepted", @second.reload.decision
    assert_equal 0, TalkInvitation.count
    assert_no_overflow
    save_evidence("talk-decisions-mobile.png")
    find("input[aria-label='Select #{@second.title}']").check
    click_button "Send email selected"
    assert_text "1 email to 1 unique user"
    assert_equal 0, TalkInvitation.count
    save_evidence("decision-confirmation-mobile.png")
    click_button "Send confirmed emails"
    assert_text "1 emails queued"
    token = captured_invitation_token(@second)
    visit talk_invitation_path(token)
    assert_button "Confirm participation"
    assert_button "Reject invitation"
    assert_no_overflow
    save_evidence("speaker-choice-mobile.png")
    click_button "Reject invitation"
    assert_text "invitation rejected"
    assert_no_button "Reject invitation"
    assert_equal "accepted", @second.reload.decision
    deliver_captured_notification("invitation rejected")
    save_evidence("speaker-rejected-mobile.png")
    visit organizer_talk_decisions_path
    assert_text "invitation rejected"
    assert_equal @second.title, first(".decision-talk > a").text
    assert_no_overflow
    save_evidence("talk-decisions-response-mobile.png")
    find("summary", text: "Message settings").click
    assert_selector "textarea[name='email_templates[talk_accepted][body]']"
    assert_no_overflow
    save_evidence("talk-decisions-settings-mobile.png")
  end

  test "submitter desktop list and detail offer secure actions and show completed acceptance" do
    set_viewport(1440, 1000)
    prepare_submitter_talks
    @proposal.decide!("accepted")
    TalkDecisionDeliveryService.send!(proposal: @proposal, decision: "accepted")
    captured_invitation_token(@proposal)
    sign_in_submitter
    visit speaker_dashboard_path
    assert_text "invitation pending"
    assert_button "Accept invitation"
    assert_button "Reject invitation"
    assert_text "Response deadline"
    assert_no_overflow
    save_evidence("submitter-list-pending-desktop.png")
    within(".proposal-list-row", text: @proposal.title) do
      assert_no_link "Preview"
      assert_no_link "Edit"
      assert_no_button "Retract to Edit"
      click_link @proposal.title
    end
    assert_text @proposal.title
    assert_text "invitation pending"
    assert_no_overflow
    save_evidence("submitter-detail-pending-desktop.png")
    click_button "Accept invitation"
    assert_text "invitation accepted"
    assert_link "Your proposals"
    deliver_captured_notification("invitation accepted")
    click_link "Your proposals"
    assert_text "invitation accepted"
    assert_no_button "Accept invitation"
    assert_no_button "Reject invitation"
    save_evidence("submitter-list-accepted-desktop.png")
    within(".proposal-list-row", text: @proposal.title) do
      assert_no_link "Preview"
      assert_no_link "Edit"
      assert_no_button "Retract to Edit"
      click_link @proposal.title
    end
    assert_text "invitation accepted"
    assert_text "Your response is final"
    assert_no_overflow
    save_evidence("submitter-detail-accepted-desktop.png")
  end

  test "submitter mobile list and detail show rejection and expired invitations" do
    set_viewport(390, 844)
    prepare_submitter_talks
    [ @proposal, @second ].each do |proposal|
      proposal.decide!("accepted")
      TalkDecisionDeliveryService.send!(proposal: proposal, decision: "accepted")
      captured_invitation_token(proposal)
    end
    expired = @second.talk_invitations.sole
    expired.update!(expires_at: 1.minute.ago)
    expired_token = URI.parse(expired.email_delivery.variables_json.fetch("confirmation_url")).path.split("/").last
    sign_in_submitter
    visit speaker_dashboard_path
    assert_text "invitation pending"
    assert_text "invitation expired"
    within(".proposal-list-row", text: @second.title) do
      assert_no_button "Accept invitation"
      assert_no_button "Reject invitation"
    end
    assert_no_overflow
    save_evidence("submitter-list-pending-mobile.png")
    within(".proposal-list-row", text: @proposal.title) do
      assert_no_link "Preview"
      assert_no_link "Edit"
      assert_no_button "Retract to Edit"
      click_link @proposal.title
    end
    assert_text "invitation pending"
    assert_button "Reject invitation"
    assert_no_overflow
    save_evidence("submitter-detail-pending-mobile.png")
    visit speaker_dashboard_path
    within(".proposal-list-row", text: @proposal.title) { click_button "Reject invitation" }
    assert_text "invitation rejected"
    deliver_captured_notification("invitation rejected")
    click_link "Your proposals"
    assert_text "invitation rejected"
    assert_no_button "Accept invitation"
    assert_no_button "Reject invitation"
    assert_no_overflow
    save_evidence("submitter-list-rejected-mobile.png")
    within(".proposal-list-row", text: @proposal.title) do
      assert_no_link "Preview"
      assert_no_link "Edit"
      assert_no_button "Retract to Edit"
      click_link @proposal.title
    end
    assert_text "invitation rejected"
    assert_text "Your response is final"
    save_evidence("submitter-detail-rejected-mobile.png")
    visit preview_speaker_proposal_path(@second)
    assert_text "invitation expired"
    assert_no_button "Accept invitation"
    assert_no_button "Reject invitation"
    save_evidence("submitter-detail-expired-mobile.png")
    visit talk_invitation_path(expired_token)
    assert_text "invitation expired"
    assert_no_button "Confirm participation"
    save_evidence("speaker-expired-mobile.png")
  end

  test "desktop and mobile filters clear selection and keep context through decisions and detail" do
    prepare_submitter_talks
    workshop = @conference.session_formats.create!(name: "Workshop", default_duration_minutes: 90)
    @second.update!(session_format: workshop)
    [ [ 1440, 1000, "desktop" ], [ 390, 844, "mobile" ] ].each do |width, height, device|
      set_viewport(width, height)
      visit speaker_dashboard_path
      if device == "mobile"
        assert_selector ".nav-menu:not([open])"
        find(".nav-menu > summary").click
      else
        assert_selector ".nav-group:not([open])", count: 3
        find(".nav-group > summary", text: /Organizer/i).click
      end
      assert_link "Talk Decisions"
      save_evidence("decision-navigation-#{device}.png")
      find(".nav-group > summary", text: /Organizer/i).click if device == "desktop" && !has_link?("Talk Decisions", wait: 0)
      click_link "Talk Decisions"
      assert_current_path organizer_talk_decisions_path
      find("input[aria-label='Select #{@second.title}']").check
      select "Talk (25 minutes)", from: "Talk type"
      assert_no_selector "input[name='proposal_ids[]']:checked"
      select "Pending", from: "Organizer Decision"
      click_button "Apply filters"
      assert_selector ".decision-talk", text: @proposal.title
      assert_no_selector ".decision-talk", text: @second.title
      assert_no_selector "input[name='proposal_ids[]']:checked"
      assert_no_overflow
      save_evidence("decision-filters-#{device}.png")
      click_link @proposal.title
      click_link "Back to talk decisions"
      assert_selector "select#organizer_decision option[selected][value='pending']"
      find("input[aria-label='Select #{@proposal.title}']").check
      click_button "Accept selected"
      assert_selector ".empty h3", text: "No matching talks"
      assert_selector ".flash.notice", text: "Decision saved for 1 talks"
      assert_includes page.current_url, "organizer_decision=pending"
      assert_includes page.current_url, "session_format_id="
      assert_no_overflow
      save_evidence("decision-empty-#{device}.png")
      click_link "Reset filters"
      assert_selector ".decision-talk", count: 2
      assert_no_selector "input[name='proposal_ids[]']:checked"
      @proposal.update_columns(decision: "pending")
    end
  end

  test "active types and accepted-first groups stay readable on desktop and mobile" do
    talk = @conference.session_formats.create!(name: "Talk", default_duration_minutes: 30)
    lightning = @conference.session_formats.create!(name: "Lightning Talk", default_duration_minutes: 7)
    workshop = @conference.session_formats.create!(name: "Workshop", default_duration_minutes: 90, active: false)
    @conference.session_formats.create!(name: "Panel", default_duration_minutes: 45, active: false)
    other = Conference.create!(name: "Other conference", slug: "other-system-types", timezone: "Asia/Jakarta")
    other.session_formats.create!(name: "Foreign type", default_duration_minutes: 20)
    @proposal.update_columns(title: "A pending talk", session_format_id: talk.id)
    @second.update_columns(title: "Z accepted lightning", session_format_id: lightning.id, decision: "accepted")
    accepted = @conference.proposals.create!(speaker_profile: @proposal.speaker_profile, title: "B accepted talk", session_format: talk)
    accepted.update_columns(status: "submitted", decision: "accepted")
    legacy = @conference.proposals.create!(speaker_profile: @proposal.speaker_profile, title: "C old workshop", session_format: workshop)
    legacy.update_columns(status: "submitted", decision: "rejected")
    [ [ 1440, 1000, "desktop" ], [ 390, 844, "mobile" ] ].each do |width, height, device|
      set_viewport(width, height)
      visit organizer_talk_decisions_path
      assert_equal [ "All talk types", "Lightning Talk (7 minutes)", "Talk (30 minutes)" ], all("#session_format_id option").map(&:text)
      assert_equal [ accepted.title, @second.title, @proposal.title, legacy.title ], all(".decision-talk > a").map(&:text)
      within(find(".decision-talk > a", text: @second.title).find(:xpath, "ancestor::tr")) { assert_text "Talk type: Lightning Talk (7 minutes)" }
      within("tr", text: legacy.title) { assert_text "Talk type: Workshop (90 minutes)" }
      assert_no_overflow
      save_evidence("active-types-accepted-first-#{device}.png")
      find("input[aria-label='Select #{legacy.title}']").check
      select "Lightning Talk (7 minutes)", from: "Talk type"
      assert_no_selector "input[name='proposal_ids[]']:checked"
      select "Accepted", from: "Organizer Decision"
      click_button "Apply filters"
      assert_selector ".decision-talk > a", text: @second.title, count: 1
      assert_selector ".decision-talk > a", count: 1
      assert_includes page.current_url, "session_format_id=#{lightning.id}"
      save_evidence("active-type-filter-#{device}.png")
      click_link "Reset filters"
      assert_selector ".decision-talk > a", count: 4
      assert_no_selector "input[name='proposal_ids[]']:checked"
    end
  end

  test "pending speaker actions and decided readable talks work on desktop and mobile" do
    prepare_submitter_talks
    @second.decide!("rejected")
    sign_in_submitter
    [ [ 1440, 1000, "desktop" ], [ 390, 844, "mobile" ] ].each do |width, height, device|
      set_viewport(width, height)
      visit speaker_dashboard_path
      assert_no_link "Talk Decisions"
      within(".proposal-list-row", text: @proposal.title) do
        assert_link "Preview"
        assert_button "Retract to Edit"
      end
      within(".proposal-list-row", text: @second.title) do
        assert_no_link "Preview"
        assert_no_link "Edit"
        assert_no_button "Retract to Edit"
        click_link @second.title
      end
      assert_text "The organizer has rejected this talk"
      assert_no_button "Retract to Edit"
      assert_no_link "Back to edit"
      assert_no_overflow
      save_evidence("organizer-rejected-detail-#{device}.png")
      visit speaker_dashboard_path
      save_evidence("pending-and-rejected-list-#{device}.png")
    end
  end

  test "accepted-author information, type, and pending or skipped queues work on desktop and mobile" do
    prepare_submitter_talks
    @proposal.decide!("rejected")
    pending = TalkDecisionDeliveryService.send!(proposal: @proposal, decision: "rejected")
    @second.decide!("accepted")
    protected_talk = @conference.proposals.create!(speaker_profile: @proposal.speaker_profile, title: "Another rejected talk from this author")
    protected_talk.update_columns(status: "submitted", decision: "rejected", session_format_id: @proposal.session_format_id)
    [ [ 1440, 1000, "desktop" ], [ 390, 844, "mobile" ] ].each do |width, height, device|
      set_viewport(width, height)
      visit organizer_talk_decisions_path(organizer_decision: "rejected")
      assert_selector ".decision-talk", count: 2
      within("tr", text: @proposal.title) do
        assert_link @proposal.title
        assert_text "Talk type: Talk (25 minutes)"
      end
      assert_no_selector "thead th", text: "Talk type"
      within("tr", text: protected_talk.title) do
        assert_text "This author has an accepted submission"
        assert_link @second.title
      end
      assert_no_overflow
      save_evidence("rejection-protection-#{device}.png")
      within("tr", text: protected_talk.title) { click_link @second.title }
      assert_selector "h1", text: @second.title
      click_link "Back to talk decisions"
      assert_includes page.current_url, "organizer_decision=rejected"
      within("tr", text: protected_talk.title) { click_button "Send Email" }
      assert_text "1 skipped because author has accepted submission"
      assert_equal "rejected", @proposal.reload.decision
      find("input[aria-label='Select #{protected_talk.title}']").check
      click_button "Send email selected"
      assert_text "0 emails to 0 unique users"
      assert_text "Skipped: Author has an accepted submission"
      assert_button "Send confirmed emails", disabled: true
      click_link "Cancel"
      visit organizer_email_deliveries_path(status: "pending")
      assert_text "Pending check: rejection email will be skipped before dispatch"
      assert_link @second.title
      assert_no_overflow
      save_evidence("rejection-queue-pending-#{device}.png")
      # The original queued snapshot remains pending until the dispatcher checks it.
      assert_equal "pending", pending.reload.status
      visit organizer_email_deliveries_path(status: "skipped")
      assert_text "This author has an accepted submission"
      assert_no_button "Retry"
      assert_no_overflow
      save_evidence("rejection-queue-skipped-#{device}.png")
    end
    EmailDeliveryService.perform!(pending)
    assert_equal "skipped", pending.reload.status
    assert_nil pending.sent_at
    visit organizer_talk_decisions_path
    find("summary", text: "Message settings").click
    click_button "Send rejection test"
    assert_text "No speaker was contacted"
    assert_equal @organizer.email, EmailDelivery.last.recipient_email
    assert_equal "sent", EmailDeliveryService.perform!(EmailDelivery.last).status
  end

  test "bulk email confirmation counts messages and users on desktop and mobile" do
    @proposal.decide!("accepted")
    @second.decide!("accepted")
    other_profile = User.create!(email: "confirmation-qa-speaker@example.com").create_speaker_profile!(name: "Second QA Speaker", bio: "Bio", location: "Jakarta")
    rejected = @conference.proposals.create!(speaker_profile: other_profile, title: "A rejected talk from another author")
    rejected.update_columns(status: "submitted", decision: "rejected")
    protected_talk = @conference.proposals.create!(speaker_profile: @proposal.speaker_profile, title: "A protected rejection from an accepted author")
    protected_talk.update_columns(status: "submitted", decision: "rejected")
    [ [ 1440, 1000, "desktop" ], [ 390, 844, "mobile" ] ].each do |width, height, device|
      set_viewport(width, height)
      visit organizer_talk_decisions_path
      all("input[name='proposal_ids[]']").each(&:check)
      counts = [ EmailDelivery.count, TalkInvitation.count ]
      click_button "Send email selected"
      assert_selector ".email-review-list"
      assert_text "Confirm decision emails"
      assert_text "3 emails to 2 unique users"
      assert_text "Acceptance: 2 emails to 1 unique user"
      assert_text "Rejection: 1 email to 1 unique user"
      assert_text "1 talk skipped. 4 talks selected."
      assert_text "Skipped: Author has an accepted submission"
      assert_equal counts, [ EmailDelivery.count, TalkInvitation.count ]
      assert_no_overflow
      save_evidence("decision-confirmation-mixed-#{device}.png")
      page.go_back
      assert_current_path organizer_talk_decisions_path
      assert_selector "h1", text: "Talk decisions"
      assert_equal counts, [ EmailDelivery.count, TalkInvitation.count ]
      all("input[name='proposal_ids[]']").each(&:check)
      click_button "Send email selected"
      assert_selector ".email-review-list"
      assert_text "3 emails to 2 unique users"
      click_link "Cancel"
      assert_selector ".decision-table"
      assert_text "Talk decisions"
      assert_equal counts, [ EmailDelivery.count, TalkInvitation.count ]
      assert_no_selector "input[name='proposal_ids[]']:checked"
    end
    find("input[aria-label='Select #{rejected.title}']").check
    click_button "Send email selected"
    assert_selector ".email-review-list"
    assert_text "Rejection: 1 email to 1 unique user"
    rejected.decide!("accepted")
    click_button "Send confirmed emails"
    assert_selector ".flash.alert", text: "Review the counts and confirm again"
    assert_text "Acceptance: 1 email to 1 unique user"
    assert_equal 0, TalkInvitation.count
    click_button "Send confirmed emails"
    assert_selector ".flash.notice", text: "1 emails queued"
    assert_equal 1, TalkInvitation.count
    assert_equal "simulate", EmailDelivery.last.delivery_mode
  end

  test "select all filtered supports partial selection, clear, filter changes, and email preview" do
    prepare_submitter_talks
    workshop = @conference.session_formats.create!(name: "Workshop", default_duration_minutes: 90)
    @second.update_columns(session_format_id: workshop.id, decision: "accepted")
    matching = @conference.proposals.create!(speaker_profile: @proposal.speaker_profile, title: "Another matching talk", session_format: @proposal.session_format)
    matching.update_columns(status: "submitted", decision: "accepted")
    @proposal.update_columns(decision: "accepted")
    [ [ 1440, 1000, "desktop" ], [ 390, 844, "mobile" ] ].each do |width, height, device|
      set_viewport(width, height)
      visit organizer_talk_decisions_path
      select "Talk (25 minutes)", from: "Talk type"
      select "Accepted", from: "Organizer Decision"
      click_button "Apply filters"
      assert_no_selector ".decision-talk", text: @second.title
      assert_text "0 of 2 filtered talks selected"
      assert_button "Clear selection", disabled: true
      click_button "Select all filtered"
      assert_selector "input[name='proposal_ids[]']:checked", count: 2
      assert_text "2 of 2 filtered talks selected"
      assert_button "Select all filtered", disabled: true
      assert_no_overflow
      save_evidence("select-all-filtered-#{device}.png")
      find("input[aria-label='Select #{matching.title}']").uncheck
      assert_text "1 of 2 filtered talks selected"
      assert_button "Select all filtered", disabled: false
      counts = [ EmailDelivery.count, TalkInvitation.count ]
      click_button "Send email selected"
      assert_selector ".email-review-list"
      assert_selector ".panel > h2", text: "1 email to 1 unique user"
      assert_text @proposal.title
      assert_no_text matching.title
      assert_no_text @second.title
      assert_equal counts, [ EmailDelivery.count, TalkInvitation.count ]
      click_link "Cancel"
      assert_text "0 of 2 filtered talks selected"
      click_button "Select all filtered"
      click_button "Clear selection"
      assert_no_selector "input[name='proposal_ids[]']:checked"
      assert_text "0 of 2 filtered talks selected"
      find("input[aria-label='Select #{@proposal.title}']").check
      assert_text "1 of 2 filtered talks selected"
      select "Rejected", from: "Organizer Decision"
      assert_no_selector "input[name='proposal_ids[]']:checked"
      assert_text "0 of 2 filtered talks selected"
      click_button "Apply filters"
      assert_text "No matching talks"
      assert_no_button "Select all filtered"
      click_link "Reset filters"
      assert_text "0 of 3 filtered talks selected"
      click_button "Select all filtered"
      assert_selector "input[name='proposal_ids[]']:checked", count: 3
      select "Workshop (90 minutes)", from: "Talk type"
      assert_no_selector "input[name='proposal_ids[]']:checked"
      click_button "Apply filters"
      assert_text "0 of 1 filtered talks selected"
      click_button "Select all filtered"
      click_button "Reject selected"
      assert_text "Decision saved for 1 talks"
      assert_equal "rejected", @second.reload.decision
      assert_equal "accepted", @proposal.reload.decision
      assert_equal "accepted", matching.reload.decision
      @second.update_columns(decision: "accepted")
    end
  end

  test "mixed email types show content and exclusions on desktop and mobile" do
    @proposal.update_columns(decision: "accepted")
    @second.update_columns(decision: "accepted")
    invitation, = TalkInvitation.create_with_token!(proposal: @second)
    invitation.create_speaker_response!(decision: "rejected", responded_at: Time.current)
    profile = User.create!(email: "rejected-qa@example.com").create_speaker_profile!(name: "Rejected QA")
    rejected = @conference.proposals.create!(speaker_profile: profile, title: "A rejected proposal")
    rejected.update_columns(status: "submitted", decision: "rejected")
    pending = @conference.proposals.create!(speaker_profile: profile, title: "An undecided proposal")
    pending.update_columns(status: "submitted")
    [ [ 1440, 1000, "desktop" ], [ 390, 844, "mobile" ] ].each do |width, height, device|
      set_viewport(width, height)
      visit organizer_talk_decisions_path
      within("tr", text: @second.title) do
        assert_no_button "Accept", exact: true
        assert_button "Reject", exact: true
        assert_button "Send Email", exact: true
      end
      save_evidence("card337-decisions-#{device}.png")
      find("summary", text: "Message settings").click
      assert_selector "legend", text: "Generic email"
      assert_no_overflow
      save_evidence("card337-settings-#{device}.png")
      click_button "Select all filtered"
      click_button "Send email selected"
      assert_text "3 emails to 2 unique users"
      assert_text "Generic: 1 email"
      assert_text "Acceptance: 1 email"
      assert_text "Rejection: 1 email"
      assert_text "Skipped: Save a decision first"
      %w[talk_generic talk_accepted talk_rejected].each { |key| assert_selector "code", text: key }
      assert_text "Secure confirmation link created when sent"
      assert_no_overflow
      save_evidence("card337-mixed-preview-#{device}.png")
    end
  end

  private

  def sign_in_submitter
    speaker = @proposal.speaker_profile.user
    raw_token, = LoginToken.issue!(email: speaker.email, ip: "127.0.0.1", user_agent: "submitter Chrome test")
    visit magic_link_path(raw_token)
  end

  def prepare_submitter_talks
    format = @conference.session_formats.create!(name: "Talk", default_duration_minutes: 25)
    track = @conference.tracks.create!(name: "Software Engineering")
    level = @conference.audience_levels.create!(name: "Intermediate")
    [ @proposal, @second ].each do |proposal|
      proposal.update!(abstract: "Practical lessons for software teams.", excerpt_summary: "Clear decisions and reliable invitations.",
        audience: "Software engineers", key_takeaways: "Design clear flows and safe mail retries.", session_format: format, track: track, audience_level: level)
    end
  end

  def captured_invitation_token(proposal)
    invitation = proposal.talk_invitations.sole
    delivery = invitation.email_deliveries.sole
    assert_equal "simulate", delivery.delivery_mode
    EmailDeliveryService.perform!(delivery)
    URI.parse(delivery.variables_json.fetch("confirmation_url")).path.split("/").last
  end

  def deliver_captured_notification(label)
    delivery = EmailDelivery.where(conference: @conference, template_key: "organizer_invitation_response").sole
    assert_equal "qa-notifications@example.com", delivery.recipient_email
    assert_equal "simulate", delivery.delivery_mode
    assert_includes delivery.body_snapshot, label
    2.times { EmailDeliveryService.perform!(delivery) }
    assert_equal "sent", delivery.reload.status
  end

  def assert_no_overflow
    assert_operator page.evaluate_script("document.documentElement.scrollWidth"), :<=, page.evaluate_script("window.innerWidth")
  end

  def set_viewport(width, height)
    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: width, height: height, deviceScaleFactor: 1, mobile: width < 760)
    assert_equal width, page.evaluate_script("window.innerWidth")
  end

  def save_evidence(filename)
    directory = ENV["TALK_DECISION_SCREENSHOT_DIR"]
    return unless directory

    browser = page.driver.browser
    size = browser.execute_cdp("Page.getLayoutMetrics").fetch("cssContentSize")
    screenshot = if filename.start_with?("decision-navigation")
      browser.execute_cdp("Page.captureScreenshot")
    else
      browser.execute_cdp("Page.captureScreenshot", captureBeyondViewport: true,
        clip: { x: 0, y: 0, width: size.fetch("width"), height: size.fetch("height"), scale: 1 })
    end
    File.binwrite(File.join(directory, filename), Base64.decode64(screenshot.fetch("data")))
  end
end
