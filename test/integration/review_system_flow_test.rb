require "test_helper"

class ReviewSystemFlowTest < ActionDispatch::IntegrationTest
  setup do
    Conference.destroy_all
    @conference = Conference.create!(name: "IDSW Review", slug: "idsw-review", timezone: "Asia/Jakarta")
    @conference.create_cfp_setting!
    @conference.email_templates.create!(template_key: "login_link", subject: "Login", body: "%{login_url}")
    @track = @conference.tracks.create!(name: "Architecture")
    @format = @conference.session_formats.create!(name: "Talk", default_duration_minutes: 25)
    @level = @conference.audience_levels.create!(name: "Advanced")
    @speaker = User.create!(email: "secret-speaker@example.com")
    profile = @speaker.create_speaker_profile!(name: "Secret Speaker", bio: "Identity must stay hidden", location: "Jakarta", affiliation: "Secret Corp")
    @proposal = @conference.proposals.create!(speaker_profile: profile, title: "Reliable distributed systems", abstract: "A content-only abstract.", excerpt_summary: "Practical techniques for reliable distributed systems.", audience: "Engineers", key_takeaways: "Practical methods", track: @track, session_format: @format, audience_level: @level)
    @proposal.update_columns(status: "submitted", submitted_at: Time.current)
    @proposal.co_speakers.create!(name: "Hidden Co-speaker", email: "hidden@example.com")
    @proposal.proposal_links.create!(label: "Secret Speaker portfolio", url: "https://secret-speaker.example.com")
    visible = @conference.custom_questions.create!(label: "Technical context", question_type: "long_text", visibility: "reviewer_visible")
    private_question = @conference.custom_questions.create!(label: "Organizer identity note", question_type: "long_text", visibility: "organizer_only")
    @proposal.proposal_answers.create!(custom_question: visible, answer_text: "Uses consensus algorithms")
    @proposal.proposal_answers.create!(custom_question: private_question, answer_text: "Secret Speaker personal detail")
  end

  test "every reviewer gets every submitted proposal without manual assignment" do
    organizer = sign_in_as("review-admin@example.com")
    organizer.ensure_role!(:organizer, @conference)
    elevate_session

    patch organizer_rubric_path, params: rubric_params
    assert_redirected_to edit_organizer_rubric_path
    rubric = @conference.active_rubric
    assert_equal 2, rubric.rubric_criteria.count
    assert_equal 3, rubric.rubric_levels.count

    reviewer = User.create!(email: "reviewer@example.com")
    reviewer.ensure_role!(:reviewer, @conference)
    second_proposal = @proposal.dup
    second_proposal.update!(title: "A second proposal", status: "submitted", submitted_at: Time.current)
    sign_in_as("reviewer@example.com")

    get reviewer_queue_path

    assert_response :success
    assert_includes response.body, @proposal.title
    assert_includes response.body, second_proposal.title
    assert_equal 2, ReviewerAssignment.where(reviewer: reviewer).count
    assignment = ReviewerAssignment.find_by!(proposal: @proposal, reviewer: reviewer)
    assert_equal reviewer, assignment.reviewer
    assert_equal rubric, assignment.rubric
  end

  test "organizer can use the reviewer perspective and submit a review" do
    organizer = sign_in_as("reviewing-organizer@example.com")
    organizer.ensure_role!(:organizer, @conference)
    elevate_session
    active_rubric

    get reviewer_queue_path

    assert_response :success
    assert_includes response.body, @proposal.title
    assignment = ReviewerAssignment.find_by!(proposal: @proposal, reviewer: organizer)

    scores = assignment.rubric.rubric_criteria.index_with { assignment.rubric.rubric_levels.first.id }
    patch submit_reviewer_assignment_review_path(assignment), params: {
      review: { recommendation: "accept", private_notes: "Organizer review" },
      scores: scores.transform_keys(&:id)
    }

    assert_redirected_to reviewer_queue_path
    assert assignment.reload.review.submitted?
  end

  test "owner adds a reviewer only after exact step-up and queues a magic-link invitation" do
    owner = sign_in_as("review-owner@example.com")
    owner.ensure_role!(:owner, @conference)
    elevate_session
    active_rubric

    post organizer_reviewers_path, params: { email: "invited-reviewer@example.com" }
    operation = PasskeyOperation.add_reviewer("invited-reviewer@example.com")
    assert_redirected_to new_passkey_verification_path(return_to: organizer_reviewers_path, operation: operation)

    UserSession.last.step_up!(operation)
    post organizer_reviewers_path, params: { email: "invited-reviewer@example.com" }

    assert_redirected_to organizer_reviewers_path
    invited = User.find_by!(email: "invited-reviewer@example.com")
    assert invited.role?(:reviewer, @conference)
    assert ReviewerAssignment.exists?(proposal: @proposal, reviewer: invited)
    delivery = EmailDelivery.where(recipient_email: invited.email, template_key: "reviewer_invitation").last
    assert delivery
    assert_includes delivery.body_snapshot, CGI.escape(reviewer_queue_path)
  end

  test "reviewer administration lists and removes an organizer through the protected flow" do
    admin = sign_in_as("reviewer-admin@example.com")
    admin.ensure_role!(:organizer, @conference)
    elevate_session
    active_rubric
    organizer = User.find_or_create_by!(email: "organizer@example.com")
    organizer_role = organizer.ensure_role!(:organizer, @conference)

    get organizer_reviewers_path

    assert_response :success
    assert_select ".list-row", text: /#{Regexp.escape(organizer.email)}.*Organizer.*1 proposal in their review pool/m

    delete organizer_reviewer_path(organizer, role: "organizer")
    operation = PasskeyOperation.remove_reviewer(organizer_role)
    assert_redirected_to new_passkey_verification_path(return_to: organizer_reviewers_path, operation: operation)

    UserSession.last.step_up!(operation)
    delete organizer_reviewer_path(organizer, role: "organizer")

    assert_redirected_to organizer_reviewers_path
    assert_not organizer.role?(:organizer, @conference)
    assert_not ReviewerAssignment.exists?(proposal: @proposal, reviewer: organizer)

    get organizer_review_progress_path
    assert_response :success
    assert_not_includes response.body, organizer.email
  end

  test "reviewer administration blocks organizer self-removal after the exact passkey check" do
    organizer = sign_in_as("reviewer-self-removal@example.com")
    organizer.ensure_role!(:organizer, @conference)
    User.create!(email: "reviewer-self-removal-peer@example.com").ensure_role!(:organizer, @conference)
    elevate_session
    organizer_role = organizer.user_roles.find_by!(conference: @conference, role: "organizer")
    operation = PasskeyOperation.remove_reviewer(organizer_role)
    UserSession.last.step_up!(operation)

    delete organizer_reviewer_path(organizer, role: "organizer")

    assert_redirected_to organizer_reviewers_path
    assert_equal "You cannot remove your own organizer access. Ask another organizer or owner to make this change.", flash[:alert]
    assert organizer.role?(:organizer, @conference)
  end

  test "reviewer administration revokes organizer API keys on organizer removal" do
    admin = sign_in_as("reviewer-key-admin@example.com")
    admin.ensure_role!(:organizer, @conference)
    elevate_session
    organizer = User.create!(email: "reviewer-key-organizer@example.com")
    organizer_role = organizer.ensure_role!(:organizer, @conference)
    _raw_token, api_key = ApiKey.issue!(user: organizer, conference: @conference, access_level: "organizer", name: "Organizer review key")
    operation = PasskeyOperation.remove_reviewer(organizer_role)
    UserSession.last.step_up!(operation)

    delete organizer_reviewer_path(organizer, role: "organizer")

    assert_redirected_to organizer_reviewers_path
    assert_not organizer.role?(:organizer, @conference)
    assert api_key.reload.revoked_at
  end

  test "reviewer administration keeps assignments when organizer removal leaves a reviewer role" do
    admin = sign_in_as("reviewer-dual-role-admin@example.com")
    admin.ensure_role!(:organizer, @conference)
    elevate_session
    active_rubric
    organizer = User.create!(email: "reviewer-dual-role-organizer@example.com")
    organizer_role = organizer.ensure_role!(:organizer, @conference)
    organizer.ensure_role!(:reviewer, @conference)
    assignment = @conference.reviewer_assignments.find_by!(proposal: @proposal, reviewer: organizer)
    operation = PasskeyOperation.remove_reviewer(organizer_role)
    UserSession.last.step_up!(operation)

    delete organizer_reviewer_path(organizer, role: "organizer")

    assert_redirected_to organizer_reviewers_path
    assert organizer.role?(:reviewer, @conference)
    assert ReviewerAssignment.exists?(assignment.id)
  end

  test "reviewer administration keeps submitted organizer review history" do
    admin = sign_in_as("reviewer-history-admin@example.com")
    admin.ensure_role!(:organizer, @conference)
    elevate_session
    active_rubric
    organizer = User.create!(email: "reviewer-history-organizer@example.com")
    organizer_role = organizer.ensure_role!(:organizer, @conference)
    assignment = @conference.reviewer_assignments.find_by!(proposal: @proposal, reviewer: organizer)
    submit_review(assignment, private_notes: "Historical organizer note", committee_comments: "Historical organizer comment")
    operation = PasskeyOperation.remove_reviewer(organizer_role)
    UserSession.last.step_up!(operation)

    delete organizer_reviewer_path(organizer, role: "organizer")

    assert_redirected_to organizer_reviewers_path
    assert_not organizer.role?(:organizer, @conference)
    assert ReviewerAssignment.exists?(assignment.id)
    assert Review.exists?(assignment.review.id)
  end

  test "reviewer sees blind content, saves, and submits a complete rubric review" do
    assignment = create_assignment("blind-reviewer@example.com")
    sign_in_as("blind-reviewer@example.com")

    get reviewer_assignment_path(assignment)
    assert_response :success
    assert_includes response.body, @proposal.title
    assert_includes response.body, "Uses consensus algorithms"
    assert_not_includes response.body, "Secret Speaker"
    assert_not_includes response.body, "Hidden Co-speaker"
    assert_not_includes response.body, "Secret Speaker portfolio"
    assert_not_includes response.body, "secret-speaker.example.com"
    assert_not_includes response.body, "Secret Speaker personal detail"
    assert_equal "in_progress", assignment.reload.status

    scores = assignment.rubric.rubric_criteria.index_with { assignment.rubric.rubric_levels.first.id }
    patch submit_reviewer_assignment_review_path(assignment), params: {
      review: { recommendation: "accept", private_notes: "Private calibration", committee_comments: "Strong practical proposal" },
      scores: scores.transform_keys(&:id)
    }

    assert_redirected_to reviewer_queue_path
    review = assignment.reload.review
    assert review.submitted?
    assert_equal 2, review.review_scores.count
    assert_equal "submitted", assignment.status
    audit = AuditEvent.where(action: "review.submitted", target_id: review.id).last
    assert_not_includes audit.before_snapshot_json.to_s, "Private calibration"
    assert_not_includes audit.after_snapshot_json.to_s, "Private calibration"
  end

  test "reviewer saves an incomplete review draft from the web form" do
    assignment = create_assignment("draft-reviewer@example.com")
    sign_in_as("draft-reviewer@example.com")

    get reviewer_assignment_path(assignment)

    assert_select "textarea[name='review[private_notes]']"

    first_criterion = assignment.rubric.rubric_criteria.first
    patch reviewer_assignment_review_path(assignment), params: {
      review: { recommendation: "", private_notes: "Notes before scoring is complete" },
      scores: { first_criterion.id => assignment.rubric.rubric_levels.first.id }
    }

    assert_redirected_to reviewer_assignment_path(assignment)
    review = assignment.reload.review
    assert_equal "draft", review.status
    assert_equal "Notes before scoring is complete", review.private_notes
    assert_equal [ first_criterion.id ], review.review_scores.pluck(:rubric_criterion_id)
    assert AuditEvent.where(action: "review.draft_saved", target_id: review.id).exists?
  end

  test "review form errors redirect with see other" do
    assignment = create_assignment("review-error-redirect@example.com")
    sign_in_as("review-error-redirect@example.com")

    patch submit_reviewer_assignment_review_path(assignment), params: { review: { recommendation: "" }, scores: {} }

    assert_response :see_other
    assert_redirected_to reviewer_assignment_path(assignment)
  end

  test "reviewer reopens and resubmits only their review with clear audit evidence" do
    assignment = create_assignment("review-update@example.com")
    strong, weak = assignment.rubric.rubric_levels.order(score: :desc).to_a
    submit_review(assignment, private_notes: "Original private note", committee_comments: "Original committee comment", recommendation: "accept", level: strong)
    review = assignment.review

    sign_in_as("review-update@example.com")
    get reviewer_queue_path
    assert_select "form[action='#{reopen_reviewer_assignment_review_path(assignment)}'] button", text: "Edit submitted review"

    patch reopen_reviewer_assignment_review_path(assignment)

    assert_redirected_to reviewer_assignment_path(assignment)
    assert_equal "in_progress", assignment.reload.status
    assert_equal "draft", review.reload.status
    reopened = AuditEvent.where(action: "review.reopened", target_id: review.id).last
    assert_equal "submitted", reopened.before_snapshot_json.fetch("status")
    assert_equal "draft", reopened.after_snapshot_json.fetch("status")
    assert_not_includes reopened.before_snapshot_json.to_s, "Original private note"
    assert_not_includes reopened.after_snapshot_json.to_s, "Original committee comment"

    scores = assignment.rubric.rubric_criteria.index_with { weak.id }
    patch submit_reviewer_assignment_review_path(assignment), params: {
      review: { recommendation: "reject", private_notes: "Updated private note", committee_comments: "Updated committee comment" },
      scores: scores.transform_keys(&:id)
    }

    assert_redirected_to reviewer_queue_path
    assert_equal "submitted", assignment.reload.status
    assert_equal "submitted", review.reload.status
    assert_equal "reject", review.recommendation
    assert_equal [ weak.id ], review.review_scores.pluck(:rubric_level_id).uniq
    resubmitted = AuditEvent.where(action: "review.resubmitted", target_id: review.id).last
    assert_equal "reject", resubmitted.after_snapshot_json.fetch("recommendation")
    assert_not_includes resubmitted.after_snapshot_json.to_s, "Updated private note"

    get review_administration_submission_path(@proposal)
    assert_includes response.body, "Reject"
    assert_includes response.body, "Weak"
  end

  test "organizer cannot reopen a submitted organizer rating from the reviewer route" do
    organizer = sign_in_as("organizer-reopen-blocked@example.com")
    organizer.ensure_role!(:organizer, @conference)
    elevate_session
    active_rubric
    assignment = @conference.reviewer_assignments.find_by!(proposal: @proposal, reviewer: organizer)
    submit_review(assignment, private_notes: "Private organizer note", committee_comments: "Committee note")

    patch reopen_reviewer_assignment_review_path(assignment)

    assert_response :see_other
    assert_redirected_to reviewer_queue_path
    assert_equal "Submitted organizer ratings must be updated in place.", flash[:alert]
    assert_equal "submitted", assignment.reload.status
    assert assignment.review.reload.submitted?
    assert_equal 0, AuditEvent.where(action: "review.reopened", target_id: assignment.review.id).count
  end

  test "reviewer cannot reopen another review" do
    assignment = create_assignment("submitted-owner@example.com")
    submit_review(assignment, private_notes: "Private", committee_comments: "Committee")
    outsider = User.create!(email: "reopen-outsider@example.com")
    outsider.ensure_role!(:reviewer, @conference)
    sign_in_as(outsider.email)

    patch reopen_reviewer_assignment_review_path(assignment)

    assert_response :not_found
    assert_equal "submitted", assignment.reload.status
    assert assignment.review.submitted?
  end

  test "reviewer sees supporting links when blind review is disabled" do
    @conference.cfp_setting.update!(blind_review_enabled: false)
    assignment = create_assignment("non-blind-reviewer@example.com")
    sign_in_as("non-blind-reviewer@example.com")

    get reviewer_assignment_path(assignment)

    assert_response :success
    assert_includes response.body, "Secret Speaker portfolio"
    assert_includes response.body, "secret-speaker.example.com"
  end

  test "submission details show speaker identity only when blind review is disabled" do
    create_assignment("identity-reviewer@example.com")
    sign_in_as("identity-reviewer@example.com")

    get review_administration_submission_path(@proposal)
    assert_response :success
    assert_select "#blind-review-status", text: "Blind review is on"
    assert_not_includes response.body, "Secret Speaker"
    assert_not_includes response.body, "Hidden Co-speaker"
    assert_not_includes response.body, "secret-speaker.example.com"

    @conference.cfp_setting.update!(blind_review_enabled: false)
    get review_administration_submission_path(@proposal)
    assert_select "#blind-review-status", text: "Blind review is off"
    assert_select ".speaker-identity", text: /Secret Speaker.*Secret Corp/m
    assert_includes response.body, "Hidden Co-speaker"
    assert_includes response.body, "secret-speaker.example.com"
    assert_not_includes response.body, "hidden@example.com"
    assert_not_includes response.body, "secret-speaker@example.com"
    assert_not_includes response.body, "Secret Speaker personal detail"
  end

  test "edited reviews warn the reviewer to submit again" do
    assignment = create_assignment("edited-warning@example.com")
    submit_review(assignment, private_notes: "Private", committee_comments: "Committee")
    other = create_assignment("edited-other@example.com")
    submit_review(other, private_notes: "Private", committee_comments: "Committee")
    other.reopen_review!
    sign_in_as("edited-warning@example.com")

    get review_administration_submission_path(@proposal)
    assert_select "#my-review-warning", count: 0
    assert_select ".field-warning", text: /1 reviewer edited a submitted review/
    assert_select ".comparison-table .pill.amber", text: "Edited, not submitted"

    patch reopen_reviewer_assignment_review_path(assignment)
    get review_administration_submission_path(@proposal)
    assert_select "#my-review-warning", text: "Your edited review is not submitted"
    assert_select ".unsubmitted-review-warning a[href='#{reviewer_assignment_path(assignment)}']"

    get reviewer_assignment_path(assignment)
    assert_select ".unsubmitted-review-warning", text: /edited but not submitted/

    get reviewer_queue_path
    assert_select "#unsubmitted-reviews-heading", text: "You have 1 unsubmitted review"
    assert_select ".unsubmitted-review-list a[href='#{reviewer_assignment_path(assignment)}']", text: @proposal.title
    assert_select ".unsubmitted-review-list .pill", text: "Edited, not submitted"
  end

  test "review pool lists saved drafts as unsubmitted reviews" do
    assignment = create_assignment("draft-pool@example.com")
    sign_in_as("draft-pool@example.com")

    get reviewer_queue_path
    assert_select "#unsubmitted-reviews-heading", count: 0

    get reviewer_assignment_path(assignment)
    patch reviewer_assignment_review_path(assignment), params: { review: { recommendation: "accept" }, scores: {} }

    get reviewer_queue_path
    assert_select "#unsubmitted-reviews-heading", text: "You have 1 unsubmitted review"
    assert_select ".unsubmitted-review-list .pill", text: "Draft"
  end

  test "reviewer conflict leaves an auditable conflicted assignment" do
    assignment = create_assignment("conflicted-reviewer@example.com")
    sign_in_as("conflicted-reviewer@example.com")

    patch reviewer_assignment_conflict_path(assignment), params: { reason: "I manage this speaker" }

    assert_redirected_to reviewer_queue_path
    assert_equal "conflicted", assignment.reload.status
    assert_equal "I manage this speaker", assignment.conflict_reason
    assert AuditEvent.where(action: "review_assignment.conflict_declared", target_id: assignment.id).exists?
    follow_redirect!
    assert_includes response.body, @proposal.title
    assert_includes response.body, "Conflicted"
  end

  test "organizer progress shows all assignment states" do
    assignment = create_assignment("progress-reviewer@example.com")
    organizer = sign_in_as("progress-admin@example.com")
    organizer.ensure_role!(:organizer, @conference)
    elevate_session

    organizer_assignment = @conference.reviewer_assignments.find_by!(proposal: @proposal, reviewer: organizer)
    submit_review(organizer_assignment, private_notes: "Organizer-only context", committee_comments: "Organizer committee note")

    get organizer_review_progress_path

    assert_response :success
    assert_includes response.body, @proposal.title
    assert_includes response.body, assignment.reviewer.email
    assert_includes response.body, organizer.email
    assert_includes response.body, "Assigned"
    assert_select "tr", text: /#{Regexp.escape(organizer.email)}.*1\/1.*100%/m

    get organizer_review_progress_path(completion: "incomplete", score_level_id: active_rubric.rubric_levels.first.id)
    assert_response :success
  end

  test "administration pages remain available after a reviewer role is removed" do
    former_reviewer = create_assignment("former-reviewer@example.com").reviewer
    retained_assignment = @conference.reviewer_assignments.find_by!(proposal: @proposal, reviewer: former_reviewer)
    submit_review(retained_assignment, private_notes: "Historical private note", committee_comments: "Historical committee note")
    second_proposal = @conference.proposals.create!(speaker_profile: @speaker.speaker_profile, title: "A later submission")
    second_proposal.update_columns(status: "submitted", submitted_at: Time.current)
    former_reviewer.user_roles.find_by!(conference: @conference, role: "reviewer").destroy!

    organizer = sign_in_as("former-reviewer-admin@example.com")
    organizer.ensure_role!(:organizer, @conference)
    elevate_session
    assignment_count = ReviewerAssignment.count

    get organizer_review_progress_path
    assert_response :success
    assert_includes response.body, former_reviewer.email
    assert_equal assignment_count, ReviewerAssignment.count

    get review_administration_submissions_path
    assert_response :success
    assert_equal assignment_count, ReviewerAssignment.count

    get review_administration_submission_path(@proposal)
    assert_response :success
    assert_includes response.body, "Historical committee note"
    assert_not_includes response.body, "Historical private note"
    assert_equal assignment_count, ReviewerAssignment.count
    assert_not ReviewerAssignment.exists?(proposal: second_proposal, reviewer: former_reviewer)
  end

  test "minimum average filter displays a numeric assignment count" do
    assignment = create_assignment("minimum-average-reviewer@example.com")
    submit_review(assignment, private_notes: "Private", committee_comments: "Visible")
    organizer = sign_in_as("minimum-average-admin@example.com")
    organizer.ensure_role!(:organizer, @conference)
    elevate_session

    get organizer_review_progress_path(minimum_average: "3")

    assert_response :success
    assert_select ".assignment-results .results-heading strong", text: "1"
    refute_match(/\{\d+=>\d+\}/, response.body)
  end

  test "review progress aggregates one decision-useful row per proposal" do
    first_assignment = create_assignment("aggregate-one@example.com")
    second_assignment = create_assignment("aggregate-two@example.com")
    strong, weak = active_rubric.rubric_levels.order(score: :desc).to_a
    submit_review(first_assignment, private_notes: "Hidden first note", committee_comments: "Visible", recommendation: "accept", level: strong)
    submit_review(second_assignment, private_notes: "Hidden second note", committee_comments: "Visible", recommendation: "reject", level: weak)
    organizer = sign_in_as("aggregate-admin@example.com")
    organizer.ensure_role!(:organizer, @conference)
    elevate_session

    get organizer_review_progress_path(recommendation: "accept")

    assert_response :success
    assert_select ".review-summary-card", count: 1
    assert_select ".review-summary-card h3", text: @proposal.title
    assert_select ".review-summary-card", text: /3 assigned.*2 submitted.*1 waiting/m
    assert_select ".review-summary-card", text: /Accept 1.*Reject 1/m
    assert_select ".review-summary-card", text: /Clarity: 1–4/
    assert_select ".review-summary-card", text: /Split decision/
    assert_select ".review-summary-card a[href='#{review_administration_submission_path(@proposal)}']"
    assert_not_includes response.body, "Hidden first note"
    assert_not_includes response.body, "Hidden second note"
  end

  test "review progress paginates 20 proposals and preserves every filter" do
    reviewer = User.create!(email: "pagination-reviewer@example.com")
    active_rubric
    reviewer.ensure_role!(:reviewer, @conference)
    20.times do |index|
      proposal = @proposal.dup
      proposal.update!(title: format("Pagination proposal %02d", index + 1), status: "submitted", submitted_at: Time.current)
    end
    organizer = sign_in_as("pagination-admin@example.com")
    organizer.ensure_role!(:organizer, @conference)
    elevate_session

    query_count = count_sql_queries do
      get organizer_review_progress_path(track_id: @track.id, reviewer_id: reviewer.id, status: "assigned")
    end

    assert_response :success
    assert_operator query_count, :<=, 35
    assert_select ".review-summary-card", count: 20
    assert_select ".results-heading", text: /Showing 1–20 of 21.*Page 1 of 2/m
    next_links = css_select("nav.pagination a[rel='next']")
    assert_equal 1, next_links.size
    next_link = next_links.first
    next_uri = URI.parse(next_link["href"])
    next_params = Rack::Utils.parse_nested_query(next_uri.query)
    assert_equal({ "track_id" => @track.id.to_s, "reviewer_id" => reviewer.id.to_s, "status" => "assigned", "page" => "2" }, next_params)

    get next_link["href"]

    assert_response :success
    assert_select ".review-summary-card", count: 1
    assert_select ".results-heading", text: /Showing 21–21 of 21.*Page 2 of 2/m
    assert_select "select[name='track_id'] option[selected][value='#{@track.id}']"
    assert_select "select[name='reviewer_id'] option[selected][value='#{reviewer.id}']"
    assert_select "select[name='status'] option[selected][value='assigned']"
  end

  test "reviewer queue uses the aggregate vocabulary without private data or GET mutation" do
    assignment = create_assignment("queue-reviewer@example.com")
    other_assignment = create_assignment("queue-peer@example.com")
    submit_review(other_assignment, private_notes: "Peer private calibration", committee_comments: "Visible committee note", recommendation: "discuss")
    sign_in_as(assignment.reviewer.email)
    assignment_count = ReviewerAssignment.count
    audit_count = AuditEvent.count

    get reviewer_queue_path

    assert_response :success
    assert_equal assignment_count, ReviewerAssignment.count
    assert_equal audit_count, AuditEvent.count
    assert_select ".review-summary-card", count: 1
    assert_select ".review-summary-card", text: /2 assigned.*1 submitted.*1 waiting/m
    assert_select ".review-summary-card", text: /Discuss 1/
    assert_select ".review-summary-card", text: /Criterion scores/
    assert_select ".review-summary-card a", text: "Compare submitted reviews"
    assert_select ".review-summary-card a", text: "Start review"
    assert_not_includes response.body, "Peer private calibration"
    assert_not_includes response.body, "Secret Speaker personal detail"

    get api_v1_reviewer_proposals_path, as: :json
    assert_response :success
    assert_equal assignment_count, ReviewerAssignment.count
    assert_equal audit_count, AuditEvent.count
  end

  test "role-aware navigation and organizer-only labels match authorization" do
    reviewer = sign_in_as("navigation-reviewer@example.com")
    active_rubric
    reviewer.ensure_role!(:reviewer, @conference)

    get reviewer_queue_path
    assert_select ".nav-group-label", text: "Yours", count: 1
    assert_select ".nav-group-label", text: "Reviewers", count: 1
    assert_select ".nav-group-label", text: "Organizer", count: 0
    assert_select ".organizer-only-label", count: 0
    assert_select ".app-nav a[aria-current='page']", text: "Review pool"
    assert_select ".app-nav a[href='#{reviewer_api_keys_path}']", text: "Reviewer API"

    organizer = sign_in_as("navigation-organizer@example.com")
    organizer.ensure_role!(:organizer, @conference)
    elevate_session
    get organizer_review_progress_path

    assert_response :success
    assert_select ".nav-group-label", text: "Yours", count: 1
    assert_select ".nav-group-label", text: "Reviewers", count: 1
    assert_select ".nav-group-label", text: "Organizer", count: 1
    assert_select ".organizer-only-label", text: "Organizer only", count: 1
    assert_select ".app-nav a[aria-current='page']", text: "Progress"

    get reviewer_api_keys_path
    assert_response :success
    assert_select ".organizer-only-label", count: 0
    assert_select "a[href='#{api_v1_reviewer_proposals_path(format: :json)}']", text: "Inspect the reviewer API response"
  end

  test "review participants compare submitted scores without private or speaker data" do
    first_assignment = create_assignment("first-comparison@example.com")
    second_assignment = create_assignment("second-comparison@example.com")
    strong, weak = active_rubric.rubric_levels.order(score: :desc).to_a
    submit_review(first_assignment, private_notes: "First private note", committee_comments: "Strong practical framing", recommendation: "accept", level: strong)
    submit_review(second_assignment, private_notes: "Second private note", committee_comments: "Evidence is too thin", recommendation: "reject", level: weak)

    sign_in_as("first-comparison@example.com")
    get review_administration_submission_path(@proposal)

    assert_response :success
    assert_select "h2", text: "Recommendations are split"
    assert_select "table.comparison-table tbody tr", count: 2
    assert_select "table.comparison-table", text: /Strong/
    assert_select "table.comparison-table", text: /Weak/
    assert_includes response.body, "Strong practical framing"
    assert_includes response.body, "Evidence is too thin"
    assert_not_includes response.body, "First private note"
    assert_not_includes response.body, "Second private note"
    assert_not_includes response.body, "Secret Speaker"
    assert_not_includes response.body, "hidden@example.com"
  end

  test "reviewers share comments and unauthorized users cannot access review administration" do
    assignment = create_assignment("comment-author@example.com")
    sign_in_as("comment-author@example.com")

    post review_administration_submission_comments_path(@proposal), params: { proposal_review_comment: { body: "Compare the clarity scores before deciding." } }

    assert_redirected_to review_administration_submission_path(@proposal, anchor: "shared-discussion")
    comment = ProposalReviewComment.last
    assert_equal assignment.reviewer, comment.author
    assert_equal @proposal, comment.proposal

    second_reviewer = User.create!(email: "comment-reader@example.com")
    second_reviewer.ensure_role!(:reviewer, @conference)
    sign_in_as(second_reviewer.email)
    get review_administration_submission_path(@proposal)
    assert_response :success
    assert_includes response.body, "Compare the clarity scores before deciding."

    sign_in_as("speaker-only@example.com")
    get review_administration_submissions_path
    assert_redirected_to root_path
  end

  test "program lead comparison hides private notes and gates shortlist and identity reveal by exact step-up" do
    assignment = create_assignment("committee-reviewer@example.com")
    submit_review(assignment, private_notes: "Never show this private note", committee_comments: "Show this committee comment")
    lead = sign_in_as("program-lead@example.com")
    lead.ensure_role!(:program_lead, @conference)
    elevate_session

    get program_lead_comparison_path
    assert_response :success
    assert_includes response.body, "Show this committee comment"
    assert_includes response.body, "Track coverage"
    assert_includes response.body, "Clarity: Strong 1"
    assert_includes response.body, "Recommendations:"
    assert_not_includes response.body, "Never show this private note"
    assert_not_includes response.body, "Secret Speaker"

    patch shortlist_program_lead_proposal_path(@proposal)
    assert_redirected_to new_passkey_verification_path(return_to: program_lead_comparison_path, operation: PasskeyOperation.shortlist(@proposal))

    UserSession.last.step_up!(PasskeyOperation.shortlist(@proposal))
    patch shortlist_program_lead_proposal_path(@proposal)
    assert_redirected_to program_lead_comparison_path
    assert_equal "shortlisted", @proposal.reload.review_state

    patch reveal_identity_program_lead_proposal_path(@proposal)
    assert_redirected_to new_passkey_verification_path(return_to: program_lead_comparison_path, operation: PasskeyOperation.identity_reveal(@proposal))

    UserSession.last.step_up!(PasskeyOperation.identity_reveal(@proposal))
    patch reveal_identity_program_lead_proposal_path(@proposal)
    assert @proposal.reload.identity_revealed?

    get program_lead_comparison_path
    assert_includes response.body, "Secret Speaker"
  end

  private

  def rubric_params
    {
      name: "Program rubric",
      committee_comments_enabled: "1",
      criteria_text: "Clarity|Is the proposal clear?\nPractical value|Will attendees use it?",
      levels_text: "Strong|4|Compelling\nMixed|2|Needs discussion\nWeak|1|Not ready"
    }
  end

  def create_assignment(email)
    reviewer = User.find_or_create_by!(email: email)
    reviewer.ensure_role!(:reviewer, @conference)
    active_rubric
    @conference.reviewer_assignments.find_by!(proposal: @proposal, reviewer: reviewer)
  end

  def active_rubric
    @conference.active_rubric || begin
      rubric = @conference.rubrics.build(name: "Program rubric")
      rubric.rubric_criteria.build(name: "Clarity", position: 0)
      rubric.rubric_criteria.build(name: "Value", position: 1)
      rubric.rubric_levels.build(label: "Strong", score: 4, position: 0)
      rubric.rubric_levels.build(label: "Weak", score: 1, position: 1)
      rubric.save!
      rubric
    end
  end

  def submit_review(assignment, private_notes:, committee_comments:, recommendation: "accept", level: nil)
    level ||= assignment.rubric.rubric_levels.first
    review = assignment.create_review!(recommendation: recommendation, private_notes: private_notes, committee_comments: committee_comments)
    assignment.rubric.rubric_criteria.each { |criterion| review.review_scores.create!(rubric_criterion: criterion, rubric_level: level) }
    review.submit!
  end

  def sign_in_as(email)
    post session_path, params: { email: email }
    get URI.parse(EmailDelivery.last.body_snapshot).request_uri
    follow_redirect!
    User.find_by!(email: email)
  end

  def elevate_session
    UserSession.last.elevate!
  end

  def count_sql_queries
    count = 0
    subscriber = lambda do |_name, _start, _finish, _id, payload|
      count += 1 unless payload[:name].in?(%w[SCHEMA TRANSACTION]) || payload[:cached]
    end
    ActiveSupport::Notifications.subscribed(subscriber, "sql.active_record") { yield }
    count
  end
end
