require "test_helper"

class PhaseOneFlowTest < ActionDispatch::IntegrationTest
  setup do
    # Keep current_conference deterministic even when the test database was
    # seeded by a previous CI run.
    Conference.destroy_all

    @conference = Conference.create!(
      name: "Indonesia Software Conference 2026",
      slug: "idsw-2026",
      timezone: "Asia/Jakarta",
      contact_email: "organizer@example.com"
    )
    @conference.create_cfp_setting!(
      public_title: "The Biggest Community-Led Developer Conference in Indonesia",
      public_intro: "Submit your talk.",
      opens_at: 1.day.ago,
      closes_at: 1.month.from_now,
      published_at: Time.current
    )
    @format = @conference.session_formats.create!(name: "Talk", default_duration_minutes: 25)
    @track = @conference.tracks.create!(name: "AI Engineering")
    @level = @conference.audience_levels.create!(name: "Intermediate")
    @tag = @conference.proposal_tags.create!(name: "AI")
    @conference.email_templates.create!(template_key: "login_link", subject: "Login", body: "%{login_url}")
    @conference.email_templates.create!(template_key: "submission_confirmation", subject: "Received %{proposal_title}", body: "Thanks %{speaker_name}")
    @conference.email_templates.create!(template_key: "co_speaker_submission_confirmation", subject: "Added %{proposal_title}", body: "Hi %{speaker_name}")
  end

  test "public CFP renders and login creates an email delivery" do
    get public_cfp_path(@conference.slug)

    assert_response :success
    assert_select "h1", text: /Community-Led/
    assert_select ".nav-menu > summary[aria-label='Toggle navigation']"
    assert_select "section.band .home-section-cta", count: 3
    assert_select ".home-section-cta .button", text: "Submit proposal", count: 3

    post session_path, params: { email: "speaker@example.com" }

    assert_redirected_to new_session_path
    assert_equal "speaker@example.com", EmailDelivery.last.recipient_email
    assert_equal "login_link", EmailDelivery.last.template_key
  end

  test "public CFP renders configured Markdown in readable sections" do
    @conference.cfp_setting.update!(
      public_intro: "Welcome developers.\n\n### When\n\n- November 21\n- November 22",
      eligibility_notes: "### Who should submit\n\nBuilders who value **practical lessons**.",
      review_process_notes: "Reviews are **blind** until shortlist.\n\n<script>alert('unsafe')</script>\n\n[Unsafe](javascript:alert('unsafe'))"
    )

    get public_cfp_path(@conference.slug)

    assert_response :success
    assert_select ".hero .markdown h3", text: "When"
    assert_select ".hero .markdown li", count: 2
    assert_select ".cfp-about-layout .markdown h3", text: "Who should submit"
    assert_select ".cfp-about-layout .markdown strong", text: "practical lessons"
    assert_select ".cfp-review-copy.markdown strong", text: "blind"
    assert_not_includes response.body, "### Who should submit"
    assert_not_includes response.body, "<script>"
    assert_not_includes response.body, "javascript:"
  end

  test "public CFP counts and charts only canonical submitted proposals" do
    @conference.cfp_setting.update!(opens_at: 1.month.ago)
    profile = User.create!(email: "chart-speaker@example.com").create_speaker_profile!(name: "Chart Speaker")
    conference_time = Time.current.in_time_zone(@conference.timezone)
    first_day = 3.days.ago(conference_time).change(hour: 1)
    second_day = 2.days.ago(conference_time).change(hour: 1)

    2.times do |index|
      proposal = @conference.proposals.create!(speaker_profile: profile, title: "Submitted #{index}")
      proposal.update_columns(status: "submitted", submitted_at: index.zero? ? first_day : second_day)
    end
    retracted_proposal = @conference.proposals.create!(speaker_profile: profile, title: "Retracted")
    retracted_proposal.update_columns(status: "submitted", submitted_at: second_day)
    retracted_proposal.retract_to_edit!
    @conference.proposals.create!(speaker_profile: profile, title: "Draft")
    @conference.proposals.create!(speaker_profile: profile, title: "Withdrawn", status: "withdrawn", submitted_at: second_day)
    @conference.proposals.submitted.first.update_columns(review_state: "shortlisted")

    get public_cfp_path(@conference.slug)

    assert_response :success
    assert_select "section.submission-momentum:last-of-type"
    assert_select "#submission-momentum-title", text: "Submissions by Day"
    assert_select ".submission-chart-y-title", text: "Submissions"
    assert_select ".submission-chart-x-title", text: "Date"
    assert_select ".submission-chart-bar", count: 4
    assert_select ".submission-chart-bar.has-submissions", count: 2
    assert_select ".submission-chart-bar[aria-label*='1 proposal']", count: 2
    assert_select ".submission-chart-summary", count: 0
    assert_select ".submission-count", text: "2 proposals submitted", count: 1
    assert_not_includes response.body, "shortlisted"
  end

  test "login link requests are rate limited by email and ip" do
    5.times do
      post session_path, params: { email: "limited@example.com" }
      assert_redirected_to new_session_path
    end

    post session_path, params: { email: "limited@example.com" }

    assert_response :too_many_requests
    assert_includes response.body, "Too many sign-in links requested"
    assert_equal 5, LoginToken.where(email: "limited@example.com").count
  end

  test "login link requests are rate limited by ip burst" do
    20.times do |index|
      post session_path, params: { email: "limited-#{index}@example.com" }
      assert_redirected_to new_session_path
    end

    post session_path, params: { email: "another-speaker@example.com" }

    assert_response :too_many_requests
    assert_includes response.body, "Try again after 1 hour"
  end

  test "login links cannot be reused" do
    post session_path, params: { email: "single-use@example.com" }
    magic_path = URI.parse(EmailDelivery.last.body_snapshot).request_uri

    get magic_path
    assert_redirected_to speaker_dashboard_path

    delete session_path
    get magic_path

    assert_redirected_to new_session_path
    follow_redirect!
    assert_includes response.body, "invalid or expired"
  end

  test "expired login links and revoked sessions cannot access protected pages" do
    post session_path, params: { email: "expired-token@example.com" }
    delivery = EmailDelivery.last
    LoginToken.last.update!(expires_at: 1.minute.ago)

    get URI.parse(delivery.body_snapshot).request_uri
    assert_redirected_to new_session_path

    sign_in_as("revoked-session@example.com")
    UserSession.last.revoke!

    get speaker_dashboard_path

    assert_redirected_to new_session_path(return_to: speaker_dashboard_path)
    follow_redirect!
    assert_includes response.body, "Your session expired"
  end

  test "speaker can draft immediately and must complete profile before final submission" do
    sign_in_as("speaker@example.com")

    get new_speaker_proposal_path
    assert_redirected_to %r{/speaker/proposals/\d+/edit}
    follow_redirect!
    assert_response :success

    proposal = Proposal.last
    get preview_speaker_proposal_path(proposal)
    assert_response :success
    assert_includes response.body, "After you submit, use"
    patch speaker_proposal_path(proposal), params: {
      proposal: proposal_params(title: "Verified RAG Receipts")
    }
    assert_redirected_to edit_speaker_proposal_path(proposal)

    patch submit_speaker_proposal_path(proposal)
    assert_redirected_to edit_speaker_profile_path(return_to: preview_speaker_proposal_path(proposal))
    follow_redirect!
    assert_includes response.body, "Complete your speaker profile"

    patch speaker_profile_path, params: {
      speaker_profile: {
        name: "Rafi",
        bio: "Builds developer tools.",
        location: "Jakarta"
      }
    }
    assert_redirected_to speaker_dashboard_path

    patch submit_speaker_proposal_path(proposal)
    assert_redirected_to speaker_dashboard_path
    assert_equal "submitted", proposal.reload.status
    assert_equal 1, EmailDelivery.where(template_key: "submission_confirmation").count
  end

  test "supporting links persist in order across draft save, edit reload, and preview" do
    sign_in_as("multiple-links@example.com")
    get new_speaker_proposal_path
    follow_redirect!

    proposal = Proposal.last
    patch speaker_proposal_path(proposal), params: {
      proposal: proposal_params(title: "Multiple supporting links").merge(
        proposal_links_attributes: {
          "0" => { url: "https://example.com/first", label: "First reference", position: 0 },
          "1" => { url: "https://example.com/second", label: "Second reference", position: 1 }
        }
      )
    }

    assert_redirected_to edit_speaker_proposal_path(proposal)
    assert_equal [ "https://example.com/first", "https://example.com/second" ], proposal.reload.proposal_links.pluck(:url)

    first_link, second_link = proposal.proposal_links.to_a
    patch speaker_proposal_path(proposal), params: {
      proposal: proposal_params(title: "Multiple supporting links").merge(
        proposal_links_attributes: {
          "0" => { id: first_link.id, url: first_link.url, label: "Updated first reference", position: 0 },
          "1" => { id: second_link.id, url: second_link.url, label: second_link.label, position: 1 },
          "2" => { url: "https://example.com/third", label: "Third reference", position: 2 }
        }
      )
    }

    assert_redirected_to edit_speaker_proposal_path(proposal)
    assert_equal [ "Updated first reference", "Second reference", "Third reference" ], proposal.reload.proposal_links.pluck(:label)

    first_link, second_link, third_link = proposal.proposal_links.to_a
    patch speaker_proposal_path(proposal), params: {
      proposal: proposal_params(title: "Multiple supporting links").merge(
        proposal_links_attributes: {
          "0" => { id: first_link.id, url: first_link.url, label: first_link.label, position: 0, _destroy: "1" },
          "1" => { id: second_link.id, url: second_link.url, label: second_link.label, position: 1 },
          "2" => { id: third_link.id, url: third_link.url, label: third_link.label, position: 2 }
        }
      )
    }

    assert_redirected_to edit_speaker_proposal_path(proposal)
    assert_equal [ "Second reference", "Third reference" ], proposal.reload.proposal_links.pluck(:label)

    get edit_speaker_proposal_path(proposal)
    assert_response :success
    assert_select "input[name='proposal[proposal_links_attributes][0][url]'][value='https://example.com/second']"
    assert_select "input[name='proposal[proposal_links_attributes][1][url]'][value='https://example.com/third']"

    get preview_speaker_proposal_path(proposal)
    assert_response :success
    assert_select "h3", text: "Supporting links"
    assert_select "a[href='https://example.com/second']", text: "Second reference"
    assert_select "a[href='https://example.com/third']", text: "Third reference"
  end

  test "speaker navigation and proposal pages expose responsive layout hooks" do
    sign_in_as("responsive-speaker@example.com")
    get new_speaker_proposal_path
    follow_redirect!
    proposal = Proposal.last

    get speaker_dashboard_path

    assert_response :success
    assert_select ".app-nav a", text: "Your Proposals"
    assert_select ".app-nav a", text: "Speaker", count: 0
    assert_select "article.panel.list-row.proposal-list-row"

    get preview_speaker_proposal_path(proposal)

    assert_response :success
    assert_select ".proposal-preview-panels" do
      assert_select ".grid.two"
      assert_select ".grid:not(.two)"
    end
  end

  test "speaker can delete only their own draft proposal" do
    sign_in_as("draft-owner@example.com")
    get new_speaker_proposal_path
    proposal = Proposal.last

    get speaker_dashboard_path
    assert_select "form[action='#{speaker_proposal_path(proposal)}'] button", text: "Delete"

    delete speaker_proposal_path(proposal)

    assert_redirected_to speaker_dashboard_path
    assert_not Proposal.exists?(proposal.id)
    deletion = AuditEvent.find_by!(action: "proposal.deleted", target_type: "Proposal", target_id: proposal.id)
    assert_equal "draft", deletion.before_snapshot_json["status"]
  end

  test "speaker cannot delete submitted or withdrawn proposals" do
    user = sign_in_as("retained-proposal@example.com")
    profile = user.ensure_speaker_profile!
    submitted = @conference.proposals.create!(speaker_profile: profile)
    submitted.update_column(:status, "submitted")
    withdrawn = @conference.proposals.create!(speaker_profile: profile, status: "withdrawn")

    get speaker_dashboard_path
    assert_select "form[action='#{speaker_proposal_path(submitted)}']", count: 0
    assert_select "form[action='#{speaker_proposal_path(withdrawn)}']", count: 0

    delete speaker_proposal_path(submitted)
    assert_redirected_to speaker_dashboard_path
    assert Proposal.exists?(submitted.id)

    delete speaker_proposal_path(withdrawn)
    assert_redirected_to speaker_dashboard_path
    assert Proposal.exists?(withdrawn.id)
  end

  test "submitted proposals require retraction before editing and show the submission warning" do
    user = sign_in_as("retraction-speaker@example.com")
    proposal = @conference.proposals.create!(speaker_profile: user.ensure_speaker_profile!, title: "Locked submission")
    proposal.update_columns(status: "submitted", submitted_at: Time.current)

    get preview_speaker_proposal_path(proposal)
    assert_response :success
    assert_select "button", text: "Retract to Edit"
    assert_includes response.body, "Select Retract to Edit before changing it"

    get edit_speaker_proposal_path(proposal)
    assert_redirected_to preview_speaker_proposal_path(proposal)
    follow_redirect!
    assert_includes response.body, "Select Retract to Edit before changing it"

    patch speaker_proposal_path(proposal), params: { proposal: { title: "Stale form change" } }
    assert_redirected_to preview_speaker_proposal_path(proposal)
    assert_equal "Locked submission", proposal.reload.title

    patch retract_speaker_proposal_path(proposal)
    assert_redirected_to edit_speaker_proposal_path(proposal)
    assert_equal "draft", proposal.reload.status
    assert AuditEvent.where(action: "proposal.retracted_to_edit", target_id: proposal.id).exists?

    patch speaker_proposal_path(proposal), params: { proposal: { title: "Editable again" } }
    assert_redirected_to edit_speaker_proposal_path(proposal)
    assert_equal "Editable again", proposal.reload.title
  end

  test "the deadline boundary permits submission and then blocks draft creation editing and submission" do
    user = sign_in_as("deadline-speaker@example.com")
    user.speaker_profile.update!(name: "Deadline Speaker", bio: "Builds reliable systems.", location: "Jakarta")
    deadline = 1.hour.from_now
    @conference.cfp_setting.update!(closes_at: deadline)

    on_time = @conference.proposals.create!(speaker_profile: user.speaker_profile, **proposal_attributes(title: "On time"))
    travel_to(deadline) do
      patch submit_speaker_proposal_path(on_time)

      assert_redirected_to speaker_dashboard_path
      assert_equal "submitted", on_time.reload.status
    end

    late = @conference.proposals.create!(speaker_profile: user.speaker_profile, **proposal_attributes(title: "Too late"))
    travel_to(deadline + 1.second) do
      get edit_speaker_proposal_path(late)
      assert_response :success
      assert_select ".deadline-passed[role='status']", text: /submission deadline has passed/i
      assert_select "form[action='#{speaker_proposal_path(late)}']", count: 0

      get preview_speaker_proposal_path(late)
      assert_response :success
      assert_select ".deadline-passed[role='status']", text: /submission deadline has passed/i
      assert_select "form[action='#{submit_speaker_proposal_path(late)}']", count: 0

      patch speaker_proposal_path(late), params: { proposal: { title: "Late change" } }
      assert_redirected_to edit_speaker_proposal_path(late)
      assert_equal "Too late", late.reload.title

      patch submit_speaker_proposal_path(late)
      assert_redirected_to preview_speaker_proposal_path(late)
      assert_equal "draft", late.reload.status

      assert_no_difference("Proposal.count") { get new_speaker_proposal_path }
      assert_redirected_to speaker_dashboard_path
    end
  end

  test "site wide deadline banner derives the current ready draft count and pluralizes it" do
    user = sign_in_as("ready-speaker@example.com")
    user.speaker_profile.update!(name: "Ready Speaker", bio: "Builds conference tools.", location: "Bandung")
    first = @conference.proposals.create!(speaker_profile: user.speaker_profile, **proposal_attributes(title: "Ready one"))
    second = @conference.proposals.create!(speaker_profile: user.speaker_profile, **proposal_attributes(title: "Ready two"))
    boundary = 2.weeks.from_now.change(hour: 12, min: 0, sec: 0)
    @conference.cfp_setting.update!(closes_at: boundary)

    travel_to(boundary - 7.days) do
      get speaker_dashboard_path
      assert_select ".deadline-banner", count: 0
    end

    travel_to(boundary - 7.days + 1.second) do
      get public_cfp_path(@conference.slug)
      assert_select ".deadline-banner[aria-label='Submission deadline reminder']", text: /2 proposals are ready to submit/
      assert_select ".deadline-banner", text: /They have every required field complete but are still drafts/

      second.update!(abstract: "")
      get speaker_dashboard_path
      assert_select ".deadline-banner", text: /1 proposal is ready to submit/
      assert_select ".deadline-banner", text: /It has every required field complete but is still a draft/

      first.update!(status: "submitted", submitted_at: Time.current)
      get speaker_dashboard_path
      assert_select ".deadline-banner", count: 0
    end
  end

  test "proposal list explains final submissions and cancellation through retraction" do
    user = sign_in_as("finality-speaker@example.com")
    proposal = @conference.proposals.create!(speaker_profile: user.speaker_profile, title: "Final proposal")
    proposal.update_columns(status: "submitted", submitted_at: Time.current)

    get speaker_dashboard_path

    assert_select "#submission-finality-title", text: "Submitted proposals are final"
    assert_includes response.body, "Retracting a proposal cancels its submission"
    assert_select "form[action='#{retract_speaker_proposal_path(proposal)}'] button[data-turbo-confirm*='Retracting cancels this submission']"
  end

  test "under-review proposals reject stale edits and retraction" do
    user = sign_in_as("under-review-speaker@example.com")
    proposal = @conference.proposals.create!(speaker_profile: user.ensure_speaker_profile!, title: "Being reviewed")
    proposal.update_columns(status: "submitted", submitted_at: Time.current)
    reviewer = User.create!(email: "started-reviewer@example.com")
    reviewer.ensure_role!(:reviewer, @conference)
    rubric = review_rubric
    assignment = @conference.reviewer_assignments.find_by!(proposal: proposal, reviewer: reviewer, rubric: rubric)
    assignment.start!

    get speaker_dashboard_path
    assert_select "span", text: "Under review — editing locked"
    assert_select "form[action='#{retract_speaker_proposal_path(proposal)}']", count: 0

    patch speaker_proposal_path(proposal), params: { proposal: { title: "Stale author change" } }
    assert_redirected_to preview_speaker_proposal_path(proposal)
    assert_equal "Being reviewed", proposal.reload.title

    patch retract_speaker_proposal_path(proposal)
    assert_redirected_to preview_speaker_proposal_path(proposal)
    follow_redirect!
    assert_includes response.body, "under review and can no longer be retracted or edited"
    assert_equal "submitted", proposal.reload.status
  end

  test "speaker cannot delete another speaker's draft proposal" do
    owner = User.create!(email: "other-owner@example.com")
    proposal = @conference.proposals.create!(speaker_profile: owner.ensure_speaker_profile!)
    sign_in_as("different-speaker@example.com")

    delete speaker_proposal_path(proposal)

    assert_response :not_found
    assert Proposal.exists?(proposal.id)
  end

  test "organizer receives submission lifecycle notifications at the configured address" do
    @conference.update!(submission_notification_email: "cfp-alerts@example.com")
    user = sign_in_as("notification-speaker@example.com")
    user.speaker_profile.update!(name: "Notification Speaker", bio: "Builds event software.", location: "Bandung")

    get new_speaker_proposal_path
    follow_redirect!
    proposal = Proposal.last
    patch speaker_proposal_path(proposal), params: { proposal: proposal_params(title: "Observable proposals") }
    assert_not EmailDelivery.exists?(template_key: "organizer_submission_updated")
    patch submit_speaker_proposal_path(proposal)

    received = EmailDelivery.find_by!(template_key: "organizer_submission_received", deliverable: proposal)
    assert_equal "cfp-alerts@example.com", received.recipient_email
    assert_includes received.subject, "Observable proposals"
    assert_not_includes received.body_snapshot, "Notification Speaker"
    assert_not_includes received.body_snapshot, "notification-speaker@example.com"
    assert_not_includes received.variables_json.to_json, "Notification Speaker"
    assert_not_includes received.variables_json.to_json, "notification-speaker@example.com"

    patch retract_speaker_proposal_path(proposal)

    assert_redirected_to edit_speaker_proposal_path(proposal)
    assert_equal "draft", proposal.reload.status
    assert proposal.withdrawn_at.present?
    retracted = EmailDelivery.find_by!(template_key: "organizer_submission_retracted", deliverable: proposal)
    assert_equal "cfp-alerts@example.com", retracted.recipient_email
    assert_not_includes retracted.body_snapshot, "Notification Speaker"
    assert_not_includes retracted.body_snapshot, "notification-speaker@example.com"
  end

  test "organizer can configure the submission notification address" do
    organizer = sign_in_as("notification-admin@example.com")
    organizer.ensure_role!(:organizer, @conference)
    UserSession.last.elevate!

    patch organizer_setup_path, params: setup_params(notification_email: "submissions@example.com")

    assert_redirected_to edit_organizer_setup_path
    assert_equal "submissions@example.com", @conference.reload.submission_notification_email
  end

  test "draft save allows incomplete required fields but rejects malformed optional fields" do
    sign_in_as("draft-validation@example.com")
    get new_speaker_proposal_path
    follow_redirect!

    proposal = Proposal.last
    patch speaker_proposal_path(proposal), params: {
      proposal: {
        title: "",
        proposal_links_attributes: {
          "0" => { url: "not-a-url", label: "Broken", position: 0 }
        }
      }
    }

    assert_response :unprocessable_entity
    assert_includes response.body, "is invalid"

    patch speaker_proposal_path(proposal), params: { proposal: { title: "" } }

    assert_redirected_to edit_speaker_proposal_path(proposal)
    assert_equal "", proposal.reload.title
  end

  test "custom url answers show field feedback on draft save" do
    question = @conference.custom_questions.create!(
      label: "Reference URL",
      question_type: "url",
      visibility: "reviewer_visible",
      position: 1
    )

    sign_in_as("answer-validation@example.com")
    get new_speaker_proposal_path
    follow_redirect!

    proposal = Proposal.last
    patch speaker_proposal_path(proposal), params: {
      proposal: proposal_params(title: "URL answer validation"),
      answers: { question.id.to_s => "notaurl" }
    }

    assert_response :unprocessable_entity
    assert_includes response.body, "Reference URL"
    assert_includes response.body, "is invalid"
  end

  test "organizer role can open submissions" do
    organizer = sign_in_as("organizer@example.com")
    organizer.ensure_role!(:organizer, @conference)
    UserSession.last.elevate!

    get organizer_submissions_path

    assert_response :success
    assert_select "h1", "Submissions"
  end

  test "organizer can view filtered audit events" do
    organizer = sign_in_as("audit-admin@example.com")
    organizer.ensure_role!(:organizer, @conference)
    UserSession.last.elevate!
    AuditEvent.create!(
      conference_id: @conference.id,
      action: "proposal.submitted",
      actor_type: "User",
      actor_id: organizer.id,
      target_type: "Proposal",
      target_id: 123,
      metadata_json: { "token_digest" => "a" * 64 },
      created_at: Time.current
    )

    get organizer_audit_events_path(action_name: "proposal.submitted")

    assert_response :success
    assert_includes response.body, "proposal.submitted"
    assert_includes response.body, "[redacted]"
    assert_not_includes response.body, "a" * 64
  end

  test "organizer audit keeps submitted rating private values visible only to the rating author" do
    author = User.create!(email: "rating-audit-author@example.com")
    author.ensure_role!(:organizer, @conference)
    other_organizer = sign_in_as("rating-audit-other@example.com")
    other_organizer.ensure_role!(:organizer, @conference)
    UserSession.last.elevate!
    AuditEvent.create!(
      conference_id: @conference.id,
      action: "review.submitted_edited",
      actor_type: "User",
      actor_id: author.id,
      target_type: "Review",
      target_id: 123,
      before_snapshot_json: { "private_notes" => "Author-only original note" },
      after_snapshot_json: { "private_notes" => "Author-only updated note" },
      created_at: Time.current
    )

    get organizer_audit_events_path

    assert_response :success
    assert_includes response.body, "Private rating values are visible only to the rating author."
    assert_not_includes response.body, "Author-only original note"
    assert_not_includes response.body, "Author-only updated note"

    reset!
    sign_in_as(author.email)
    UserSession.last.elevate!
    get organizer_audit_events_path

    assert_response :success
    assert_includes response.body, "Author-only original note"
    assert_includes response.body, "Author-only updated note"
  end

  test "organizer publish is blocked until setup checklist is complete" do
    organizer = sign_in_as("setup-admin@example.com")
    organizer.ensure_role!(:organizer, @conference)
    UserSession.last.elevate!
    @conference.cfp_setting.update!(published_at: nil)
    @conference.tracks.update_all(active: false)

    post publish_organizer_setup_path

    assert_redirected_to edit_organizer_setup_path
    assert_nil @conference.cfp_setting.reload.published_at
    follow_redirect!
    assert_includes response.body, "Cannot publish yet"
    assert_includes response.body, "Tracks"
  end

  test "organizer cannot remove fixed options already used by proposals" do
    organizer = sign_in_as("fixed-option-admin@example.com")
    organizer.ensure_role!(:organizer, @conference)
    UserSession.last.elevate!
    proposal = @conference.proposals.create!(
      speaker_profile: organizer.ensure_speaker_profile!,
      title: "Uses track",
      track: @track
    )

    patch organizer_setup_path, params: setup_params(tracks_text: "New Track")

    assert_response :unprocessable_entity
    assert_includes response.body, "Cannot remove track already used by proposals"
    assert @track.reload.active?
    assert_equal @track.id, proposal.reload.track_id
  end

  test "proposal editor shows explicit link and co-speaker controls" do
    sign_in_as("proposal-ux@example.com")
    get new_speaker_proposal_path
    follow_redirect!

    assert_response :success
    assert_includes response.body, "Add link"
    assert_includes response.body, "Add co-speaker"
    assert_includes response.body, "Email, optional"
    assert_includes response.body, "Attach up to 5 links"
    assert_includes response.body, "Talk (25 minutes)"
    assert_select "textarea[name='proposal[excerpt_summary]'][maxlength='160']"
    assert_select "input[name='proposal[duration_minutes]']", count: 0
  end

  test "excerpt summary is limited to 160 characters" do
    sign_in_as("excerpt-validation@example.com")
    get new_speaker_proposal_path
    follow_redirect!

    proposal = Proposal.last
    patch speaker_proposal_path(proposal), params: {
      proposal: proposal_params(title: "Concise promotion copy").merge(excerpt_summary: "x" * 161)
    }

    assert_response :unprocessable_entity
    assert_includes response.body, "Excerpt summary is too long"
  end

  test "organizer can edit reorder and deactivate custom questions without deleting answers" do
    organizer = sign_in_as("question-admin@example.com")
    organizer.ensure_role!(:organizer, @conference)
    UserSession.last.elevate!
    question = @conference.custom_questions.create!(
      label: "Original question",
      question_type: "long_text",
      visibility: "reviewer_visible",
      position: 4
    )
    proposal = @conference.proposals.create!(
      speaker_profile: User.find_by!(email: "question-admin@example.com").ensure_speaker_profile!,
      title: "Answered proposal"
    )
    question.proposal_answers.create!(proposal: proposal, answer_text: "Answered")

    patch organizer_setup_path, params: setup_params(
      custom_questions: {
        question.id.to_s => {
          label: "Updated question",
          help_text: "Updated help",
          question_type: "single_select",
          visibility: "organizer_only",
          required: "1",
          position: "1",
          options_text: "Ignored because answered"
        }
      }
    )

    assert_redirected_to edit_organizer_setup_path
    question.reload
    assert_equal "Updated question", question.label
    assert_equal "long_text", question.question_type
    assert_equal "organizer_only", question.visibility
    assert_equal 1, question.position

    patch organizer_setup_path, params: setup_params(
      custom_questions: {
        question.id.to_s => {
          label: question.label,
          help_text: question.help_text,
          visibility: question.visibility,
          required: "1",
          position: question.position.to_s,
          deactivate: "1"
        }
      }
    )

    assert_redirected_to edit_organizer_setup_path
    assert_not question.reload.active?
    assert_equal 1, question.proposal_answers.count
  end

  test "organizer can inspect and retry failed email deliveries" do
    organizer = sign_in_as("outbox-admin@example.com")
    organizer.ensure_role!(:organizer, @conference)
    UserSession.last.elevate!
    failed = @conference.email_deliveries.create!(
      template_key: "submission_confirmation",
      recipient_email: "speaker@example.com",
      subject: "Old subject",
      body_snapshot: "Old body",
      delivery_mode: "simulate",
      status: "failed",
      failed_at: Time.current,
      error_message: "Provider failed",
      variables_json: { "proposal_title" => "Retry talk", "speaker_name" => "Rafi" },
      metadata_json: {}
    )

    get organizer_email_deliveries_path(status: "failed")
    assert_response :success
    assert_includes response.body, "Provider failed"

    post retry_organizer_email_delivery_path(failed)

    assert_redirected_to organizer_email_deliveries_path(status: "failed")
    retry_delivery = EmailDelivery.where(retry_of: failed).last
    assert_equal "pending", retry_delivery.status
    assert_enqueued_with(job: EmailDeliveryJob, args: [ retry_delivery ])
    assert_equal "Retry talk", retry_delivery.variables_json["proposal_title"]
  end

  private

  def sign_in_as(email)
    post session_path, params: { email: email }
    user = User.find_by!(email: email)
    user.ensure_speaker_profile!
    get URI.parse(EmailDelivery.last.body_snapshot).request_uri
    follow_redirect!
    user
  end

  def proposal_params(title:)
    {
      title: title,
      abstract: "A practical talk about verifiable answers in RAG systems.",
      excerpt_summary: "Learn how verifiable receipts make generated answers easier to trust.",
      session_format_id: @format.id,
      track_id: @track.id,
      audience_level_id: @level.id,
      audience: "Backend and AI engineers.",
      key_takeaways: "How to issue receipts.\nHow to verify generated answers.",
      proposal_tag_ids: [ @tag.id ],
      proposal_links_attributes: {
        "0" => { url: "https://example.com", label: "Reference", position: 0 }
      },
      co_speakers_attributes: {
        "0" => { name: "Co Speaker", email: "co@example.com", position: 0 }
      }
    }
  end

  def proposal_attributes(title:)
    proposal_params(title:).except(:proposal_tag_ids, :proposal_links_attributes, :co_speakers_attributes)
  end

  def setup_params(custom_questions: {}, tracks_text: nil, notification_email: nil)
    {
      conference: {
        name: @conference.name,
        slug: @conference.slug,
        starts_on: @conference.starts_on,
        ends_on: @conference.ends_on,
        location_name: @conference.location_name,
        timezone: @conference.timezone,
        contact_email: @conference.contact_email,
        submission_notification_email: notification_email,
        description: @conference.description
      },
      cfp_setting: {
        public_title: @conference.cfp_setting.public_title,
        blind_review_enabled: @conference.cfp_setting.blind_review_enabled,
        opens_at: @conference.cfp_setting.opens_at,
        closes_at: @conference.cfp_setting.closes_at,
        edit_deadline_at: @conference.cfp_setting.edit_deadline_at,
        public_intro: @conference.cfp_setting.public_intro,
        eligibility_notes: @conference.cfp_setting.eligibility_notes,
        review_process_notes: @conference.cfp_setting.review_process_notes
      },
      tracks_text: tracks_text || @conference.tracks.active.map(&:name).join("\n"),
      formats_text: @conference.session_formats.active.map { |format| [ format.name, format.default_duration_minutes ].compact.join("|") }.join("\n"),
      levels_text: @conference.audience_levels.active.map(&:name).join("\n"),
      tags_text: @conference.proposal_tags.active.map(&:name).join("\n"),
      custom_questions: custom_questions
    }
  end

  def review_rubric
    rubric = @conference.rubrics.build(name: "Lifecycle rubric")
    rubric.rubric_criteria.build(name: "Clarity", position: 0)
    rubric.rubric_levels.build(label: "Strong", score: 4, position: 0)
    rubric.rubric_levels.build(label: "Weak", score: 1, position: 1)
    rubric.save!
    rubric
  end
end
