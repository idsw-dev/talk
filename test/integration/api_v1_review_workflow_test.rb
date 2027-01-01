require "test_helper"

class ApiV1ReviewWorkflowTest < ActionDispatch::IntegrationTest
  setup do
    Conference.destroy_all
    @conference = Conference.create!(name: "IDSW API", slug: "idsw-api", timezone: "Asia/Jakarta")
    @conference.create_cfp_setting!(blind_review_enabled: true)
    @conference.email_templates.create!(template_key: "login_link", subject: "Login", body: "%{login_url}")
    @track = @conference.tracks.create!(name: "Architecture")
    @format = @conference.session_formats.create!(name: "Talk", default_duration_minutes: 25)
    @audience_level = @conference.audience_levels.create!(name: "Advanced")
    @rubric = create_rubric
    @proposal = create_submitted_proposal(
      email: "secret-speaker@example.com",
      name: "Secret Speaker",
      title: "Reliable distributed systems"
    )
    @proposal.speaker_profile.update!(
      affiliation: "Secret Corp",
      organizer_notes: "Private organizer note",
      website_url: "https://secret-speaker.example.com"
    )
    @proposal.co_speakers.create!(name: "Hidden Co-speaker", email: "hidden@example.com", affiliation: "Hidden Corp")
    @proposal.proposal_links.create!(label: "Secret Speaker portfolio", url: "https://secret-speaker.example.com/talks")
    reviewer_question = @conference.custom_questions.create!(label: "Technical context", question_type: "long_text", visibility: "reviewer_visible")
    organizer_question = @conference.custom_questions.create!(label: "Organizer identity note", question_type: "long_text", visibility: "organizer_only")
    @proposal.proposal_answers.create!(custom_question: reviewer_question, answer_text: "Uses consensus algorithms")
    @proposal.proposal_answers.create!(custom_question: organizer_question, answer_text: "Secret Speaker personal detail")
  end

  test "API returns JSON authentication and role errors without redirects" do
    get api_v1_reviewer_proposals_path, as: :json
    assert_response :unauthorized
    assert_equal "authentication_required", response_json.dig("error", "code")

    sign_in_as("speaker-only@example.com")
    get api_v1_reviewer_proposals_path, as: :json
    assert_response :forbidden
    assert_equal "reviewer_access_required", response_json.dig("error", "code")

    reviewer = User.find_by!(email: "speaker-only@example.com")
    reviewer.ensure_role!(:reviewer, @conference)
    get api_v1_organizer_proposals_path, as: :json
    assert_response :forbidden
    assert_equal "organizer_access_required", response_json.dig("error", "code")

    organizer = sign_in_as("organizer@example.com")
    organizer.ensure_role!(:organizer, @conference)
    get api_v1_organizer_proposals_path, as: :json
    assert_response :forbidden
    assert_equal "organizer_access_required", response_json.dig("error", "code")
  end

  test "reviewer generates a six-month key and uses it as a bearer credential" do
    reviewer = sign_in_reviewer("key-reviewer@example.com")

    post reviewer_api_keys_path, params: { name: "Review CLI" }

    assert_response :created
    api_key = reviewer.api_keys.find_by!(conference: @conference, access_level: "reviewer")
    raw_token = response.body.match(/idsw_[A-Za-z0-9_-]+/).to_s
    assert raw_token.present?
    assert_includes response.body, "curl --fail-with-body"
    assert_includes response.body, "/api/v1/reviewer/proposals"
    assert_includes response.body, "Create a reusable Codex skill named `idsw-cfp-reviewer`"
    assert_includes response.body, "REVIEWER_API_KEY"
    assert_includes response.body, "data-controller=\"clipboard\""
    assert_not_includes response.body, api_key.token_digest
    assert_in_delta 6.months.from_now, api_key.expires_at, 2.seconds

    reset!
    get api_v1_reviewer_proposals_path, headers: { "Authorization" => "Bearer #{raw_token}" }, as: :json

    assert_response :success
    assert_equal reviewer.id, api_key.reload.user_id
    assert api_key.last_used_at.present?
  end

  test "organizer generates a scoped key that works without a session or passkey assertion" do
    organizer = sign_in_organizer("key-organizer@example.com")

    post organizer_api_keys_path, params: { name: "Organizer export" }

    assert_response :created
    raw_token = response.body.match(/idsw_[A-Za-z0-9_-]+/).to_s
    assert_includes response.body, "Create a reusable Codex skill named `idsw-cfp-organizer`"
    assert_includes response.body, "ORGANIZER_API_KEY"
    assert_includes response.body, "/api/v1/organizer/proposals?status=submitted"
    assert_includes response.body, "To revise a submitted organizer rating"
    assert_includes response.body, "The rating keeps its ID and `submitted` status."
    assert_not_includes response.body, "/api/v1/organizer/proposals/:proposal_id/rating/reopen"
    api_key = organizer.api_keys.find_by!(conference: @conference, access_level: "organizer")
    assert_equal ApiKey.digest(raw_token), api_key.token_digest

    reset!
    get api_v1_organizer_proposals_path, headers: { "Authorization" => "Bearer #{raw_token}" }, as: :json
    assert_response :success

    get api_v1_reviewer_proposals_path, headers: { "Authorization" => "Bearer #{raw_token}" }, as: :json
    assert_response :forbidden
    assert_equal "reviewer_access_required", response_json.dig("error", "code")
  end

  test "organizer can inspect and key the exact redacted reviewer API surface" do
    organizer = sign_in_organizer("reviewer-surface-organizer@example.com")

    get reviewer_api_keys_path

    assert_response :success
    assert_includes response.body, "Inspect the reviewer API response"
    assert_not_includes response.body, "Organizer only"

    get api_v1_reviewer_proposals_path, as: :json

    assert_response :success
    session_body = response.body
    assert_equal [ @proposal.id ], response_json.dig("proposals", "unreviewed").pluck("id")
    [ "Secret Speaker", "secret-speaker@example.com", "Private organizer note", "Secret Speaker personal detail" ].each do |secret|
      assert_not_includes session_body, secret
    end

    post reviewer_api_keys_path, params: { name: "Reviewer-compatible export" }
    assert_response :created
    raw_token = response.body.match(/idsw_[A-Za-z0-9_-]+/).to_s
    reviewer_key = organizer.api_keys.find_by!(conference: @conference, access_level: "reviewer")
    assert_equal ApiKey.digest(raw_token), reviewer_key.token_digest

    reset!
    get api_v1_reviewer_proposals_path, headers: { "Authorization" => "Bearer #{raw_token}" }, as: :json

    assert_response :success
    assert_equal JSON.parse(session_body), response_json
    assert_not_includes response.body, "Private organizer note"
  end

  test "normal reviewer cannot access organizer API navigation or endpoints" do
    sign_in_reviewer("surface-reviewer@example.com")

    get reviewer_api_keys_path
    assert_response :success
    assert_select ".app-nav a", text: "Organizer API", count: 0

    get organizer_api_keys_path
    assert_redirected_to root_path

    get api_v1_organizer_proposals_path, as: :json
    assert_response :forbidden
    assert_equal "organizer_access_required", response_json.dig("error", "code")
  end

  test "expired revoked and role-orphaned keys cannot authorize API requests" do
    reviewer = User.create!(email: "disabled-key-reviewer@example.com")
    role = reviewer.ensure_role!(:reviewer, @conference)
    expired_token, expired_key = ApiKey.issue!(user: reviewer, conference: @conference, access_level: "reviewer", name: "Expired")
    expired_key.update!(expires_at: 1.second.ago)

    get api_v1_reviewer_proposals_path, headers: { "Authorization" => "Bearer #{expired_token}" }, as: :json
    assert_response :unauthorized
    assert_equal "invalid_api_key", response_json.dig("error", "code")

    revoked_token, revoked_key = ApiKey.issue!(user: reviewer, conference: @conference, access_level: "reviewer", name: "Revoked")
    revoked_key.revoke!
    get api_v1_reviewer_proposals_path, headers: { "Authorization" => "Bearer #{revoked_token}" }, as: :json
    assert_response :unauthorized

    orphaned_token, = ApiKey.issue!(user: reviewer, conference: @conference, access_level: "reviewer", name: "Role removed")
    role.destroy!
    get api_v1_reviewer_proposals_path, headers: { "Authorization" => "Bearer #{orphaned_token}" }, as: :json
    assert_response :forbidden
    assert_equal "reviewer_access_required", response_json.dig("error", "code")
  end

  test "reviewer list splits submitted ratings from remaining work and leaks no blind fields" do
    reviewer = sign_in_reviewer("reviewer@example.com")
    reviewed_assignment = @conference.reviewer_assignments.find_by!(proposal: @proposal, reviewer: reviewer)
    submit_review(reviewed_assignment)
    unreviewed = create_submitted_proposal(email: "second-secret@example.com", name: "Second Secret", title: "Unreviewed proposal")

    get api_v1_reviewer_proposals_path, as: :json

    assert_response :success
    payload = response_json
    assert_equal [ unreviewed.id ], payload.dig("proposals", "unreviewed").pluck("id")
    assert_equal [ @proposal.id ], payload.dig("proposals", "reviewed").pluck("id")
    assert_equal @rubric.id, payload.dig("rubric", "id")
    assert_equal "Uses consensus algorithms", payload.dig("proposals", "reviewed", 0, "reviewer_answers", 0, "value")
    assert_equal [], payload.dig("proposals", "reviewed", 0, "supporting_links")

    assert_not AuditEvent.where(action: "review_assignment.viewed", actor_id: reviewer.id).exists?

    body = response.body
    %w[secret-speaker@example.com hidden@example.com].each { |secret| assert_not_includes body, secret }
    [ "Secret Speaker", "Hidden Co-speaker", "Secret Corp", "Hidden Corp", "Private organizer note", "Secret Speaker personal detail", "secret-speaker.example.com" ].each do |secret|
      assert_not_includes body, secret
    end
  end

  test "reviewer creates updates and submits a rubric-validated rating" do
    sign_in_reviewer("rating-reviewer@example.com")
    scores = score_params(@rubric.rubric_levels.first)

    put api_v1_reviewer_proposal_rating_path(@proposal), params: {
      rating: { recommendation: "accept", private_notes: "First draft", scores: scores }
    }, as: :json
    assert_response :created
    rating_id = response_json.dig("rating", "id")
    assert_equal "draft", response_json.dig("rating", "status")

    replacement_level = @rubric.rubric_levels.last
    first_criterion = @rubric.rubric_criteria.first
    put api_v1_reviewer_proposal_rating_path(@proposal), params: {
      rating: { recommendation: "discuss", private_notes: "Revised", scores: { first_criterion.id => replacement_level.id } }
    }, as: :json
    assert_response :success
    assert_equal rating_id, response_json.dig("rating", "id")
    assert_equal replacement_level.id, response_json.dig("rating", "scores").find { |score| score["criterion_id"] == first_criterion.id }["level_id"]

    post submit_api_v1_reviewer_proposal_rating_path(@proposal), params: {
      rating: { recommendation: "discuss", scores: {} }
    }, as: :json
    assert_response :success
    assert_equal "submitted", response_json.dig("rating", "status")

    put api_v1_reviewer_proposal_rating_path(@proposal), params: { rating: { recommendation: "reject", scores: {} } }, as: :json
    assert_response :unprocessable_entity
    assert_equal "invalid_rating", response_json.dig("error", "code")

    post reopen_api_v1_reviewer_proposal_rating_path(@proposal), as: :json
    assert_response :success
    assert_equal "draft", response_json.dig("rating", "status")

    post submit_api_v1_reviewer_proposal_rating_path(@proposal), params: {
      rating: { recommendation: "reject", private_notes: "Corrected rating", scores: score_params(replacement_level) }
    }, as: :json
    assert_response :success
    assert_equal "submitted", response_json.dig("rating", "status")
    assert AuditEvent.where(action: "review.resubmitted", actor_id: User.find_by!(email: "rating-reviewer@example.com").id).exists?
  end

  test "rating rejects unknown rubric IDs incomplete submission and disabled committee comments" do
    sign_in_reviewer("invalid-rating-reviewer@example.com")

    put api_v1_reviewer_proposal_rating_path(@proposal), params: {
      rating: { recommendation: "accept", scores: { "999999" => @rubric.rubric_levels.first.id } }
    }, as: :json
    assert_response :unprocessable_entity
    assert_equal "invalid_scores", response_json.dig("error", "code")

    first_criterion = @rubric.rubric_criteria.first
    put api_v1_reviewer_proposal_rating_path(@proposal), params: {
      rating: { recommendation: "accept", scores: { first_criterion.id => "999999" } }
    }, as: :json
    assert_response :unprocessable_entity
    assert_equal "invalid_scores", response_json.dig("error", "code")

    post submit_api_v1_reviewer_proposal_rating_path(@proposal), params: {
      rating: { recommendation: "accept", scores: { first_criterion.id => @rubric.rubric_levels.first.id } }
    }, as: :json
    assert_response :unprocessable_entity
    assert response_json.dig("error", "details").key?("review_scores")

    post submit_api_v1_reviewer_proposal_rating_path(@proposal), params: {
      rating: { recommendation: "not_a_recommendation", committee_comments: "Not enabled", scores: {} }
    }, as: :json
    assert_response :unprocessable_entity
    assert_equal "invalid_rating", response_json.dig("error", "code")
    details = response_json.dig("error", "details")
    assert details.key?("recommendation")
    assert details.key?("committee_comments")
  end

  test "elevated organizer lists revealed proposals and submitted submitters" do
    draft = create_draft_proposal(email: "draft-only@example.com", name: "Draft Only", title: "Draft proposal")
    organizer = sign_in_organizer("api-organizer@example.com")

    get api_v1_organizer_proposals_path, as: :json
    assert_response :success
    assert_equal @rubric.id, response_json.dig("rubric", "id")
    proposals = response_json.fetch("proposals")
    revealed = proposals.find { |proposal| proposal["id"] == @proposal.id }
    assert_equal "Secret Speaker", revealed.dig("speaker", "name")
    assert_equal "secret-speaker@example.com", revealed.dig("speaker", "email")
    assert_equal "Hidden Co-speaker", revealed.dig("co_speakers", 0, "name")
    assert_equal "Secret Speaker personal detail", revealed.fetch("answers").find { |answer| answer["visibility"] == "organizer_only" }["value"]
    assert proposals.any? { |proposal| proposal["id"] == draft.id }
    assert_nil revealed["rating"]

    get api_v1_organizer_submitters_path, as: :json
    assert_response :success
    submitters = response_json.fetch("submitters")
    assert_equal [ @proposal.speaker_profile.id ], submitters.pluck("id")
    assert_equal "secret-speaker@example.com", submitters.first["email"]
    assert_equal [ @proposal.id ], submitters.first.fetch("proposals").pluck("id")
    assert organizer.role?(:organizer, @conference)
  end

  test "submitter decisions support unique pending contacts without accepted authors or other conference data" do
    pending_profile = @proposal.speaker_profile
    second_pending = @proposal.dup
    second_pending.title = "Second pending talk"
    second_pending.save!
    pending_rejected = @proposal.dup
    pending_rejected.update!(title: "Rejected talk by pending author", decision: "rejected")

    mixed = create_submitted_proposal(email: "mixed@example.com", name: "Mixed Author", title: "Pending talk")
    accepted = mixed.dup
    accepted.update!(title: "Accepted talk", decision: "accepted")
    rejected = create_submitted_proposal(email: "rejected@example.com", name: "Rejected Author", title: "Rejected talk")
    rejected.update!(decision: "rejected")

    draft = create_draft_proposal(email: "draft@example.com", name: "Draft Author", title: "Draft talk")
    withdrawn = create_submitted_proposal(email: "withdrawn@example.com", name: "Withdrawn Author", title: "Withdrawn talk")
    withdrawn.update!(status: "withdrawn")
    [ "draft", "withdrawn" ].each do |status|
      inactive = @proposal.dup
      inactive.update!(title: "Inactive accepted talk", status: status, decision: "accepted")
    end

    other_conference = Conference.create!(name: "Other", slug: "other", timezone: "Asia/Jakarta")
    other_accepted = other_conference.proposals.create!(speaker_profile: pending_profile, title: "Other accepted talk")
    other_accepted.update_columns(status: "submitted", decision: "accepted")
    other_only = other_conference.proposals.create!(speaker_profile: draft.speaker_profile, title: "Other pending talk")
    other_only.update_columns(status: "submitted")

    organizer = sign_in_organizer("decision-export@example.com")
    raw_token, = ApiKey.issue!(user: organizer, conference: @conference, access_level: "organizer", name: "Decision export")
    reset!
    headers = { "Authorization" => "Bearer #{raw_token}" }
    get api_v1_organizer_submitters_path, headers: headers, as: :json
    assert_response :success
    submitters = response_json.fetch("submitters")
    assert_equal [ pending_profile.id, mixed.speaker_profile_id, rejected.speaker_profile_id ].sort, submitters.pluck("id").sort
    pending = submitters.find { |submitter| submitter["id"] == pending_profile.id }
    assert_equal [ @proposal.id, second_pending.id, pending_rejected.id ].sort, pending.fetch("proposals").pluck("id").sort
    mixed_decisions = submitters.find { |submitter| submitter["id"] == mixed.speaker_profile_id }.fetch("proposals").pluck("organizer_decision")
    assert_equal %w[accepted pending], mixed_decisions.sort
    eligible = submitters.select do |submitter|
      decisions = submitter.fetch("proposals").pluck("organizer_decision")
      decisions.include?("pending") && !decisions.include?("accepted")
    end.uniq { |submitter| submitter["id"] }
    assert_equal 1, eligible.length
    assert_equal [ { "id" => pending_profile.id, "name" => pending_profile.name, "email" => pending_profile.user.email } ], eligible.map { |submitter| submitter.slice("id", "name", "email") }

    get api_v1_organizer_proposals_path, params: { status: "submitted" }, headers: headers, as: :json
    assert_response :success
    proposals = response_json.fetch("proposals")
    assert_equal [ @proposal.id, second_pending.id, pending_rejected.id, mixed.id, accepted.id, rejected.id ].sort, proposals.pluck("id").sort
    assert_equal "pending", proposals.find { |proposal| proposal["id"] == @proposal.id }.fetch("organizer_decision")
    assert_equal "accepted", proposals.find { |proposal| proposal["id"] == accepted.id }.fetch("organizer_decision")
    assert_equal "rejected", proposals.find { |proposal| proposal["id"] == rejected.id }.fetch("organizer_decision")
  end

  test "submitter endpoint requires current conference organizer access" do
    get api_v1_organizer_submitters_path, as: :json
    assert_response :unauthorized

    organizer = sign_in_as("unelevated-export@example.com")
    organizer.ensure_role!(:organizer, @conference)
    get api_v1_organizer_submitters_path, as: :json
    assert_response :forbidden

    reset!
    reviewer = sign_in_reviewer("reviewer-export@example.com")
    reviewer_token, = ApiKey.issue!(user: reviewer, conference: @conference, access_level: "reviewer", name: "Reviewer export")
    reset!
    get api_v1_organizer_submitters_path, headers: { "Authorization" => "Bearer #{reviewer_token}" }, as: :json
    assert_response :forbidden

    other = Conference.create!(name: "Other export", slug: "other-export", timezone: "Asia/Jakarta")
    organizer.ensure_role!(:organizer, other)
    other_token, = ApiKey.issue!(user: organizer, conference: other, access_level: "organizer", name: "Other conference export")
    get api_v1_organizer_submitters_path, headers: { "Authorization" => "Bearer #{other_token}" }, as: :json
    assert_response :unauthorized
    assert_equal "invalid_api_key", response_json.dig("error", "code")
  end

  test "organizer decisions remain independent of a submitted rating and review state" do
    sign_in_organizer("independent-decision@example.com")
    post submit_api_v1_organizer_proposal_rating_path(@proposal), params: {
      rating: { recommendation: "accept", scores: score_params(@rubric.rubric_levels.first) }
    }, as: :json
    assert_response :created
    @proposal.shortlist!

    get api_v1_organizer_proposals_path, params: { status: "submitted" }, as: :json
    assert_response :success
    proposal = response_json.fetch("proposals").first
    assert_equal "submitted", proposal.dig("rating", "status")
    assert_equal "accept", proposal.dig("rating", "recommendation")
    assert_equal "shortlisted", proposal.fetch("review_state")
    assert_equal "pending", proposal.fetch("organizer_decision")

    get api_v1_organizer_submitters_path, as: :json
    assert_response :success
    assert_equal "pending", response_json.dig("submitters", 0, "proposals", 0, "organizer_decision")
  end

  test "elevated organizer can rate a submitted proposal through the shared review rules" do
    organizer = sign_in_organizer("rating-organizer@example.com")

    post submit_api_v1_organizer_proposal_rating_path(@proposal), params: {
      rating: { recommendation: "lean_accept", scores: score_params(@rubric.rubric_levels.first) }
    }, as: :json

    assert_response :created
    assert_equal "submitted", response_json.dig("rating", "status")
    assignment = ReviewerAssignment.find_by!(proposal: @proposal, reviewer: organizer)
    assert assignment.review.submitted?

    assert_not AuditEvent.where(action: "review_assignment.created", target_id: assignment.id).exists?

    put api_v1_organizer_proposal_rating_path(@proposal), params: {
      rating: { recommendation: "reject", scores: {} }
    }, as: :json
    assert_response :success
    assert_equal "submitted", response_json.dig("rating", "status")
    assert_equal "reject", response_json.dig("rating", "recommendation")
    assert_equal 0, AuditEvent.where(action: "review_assignment.created", target_id: assignment.id).count

    get api_v1_organizer_proposals_path, params: { status: "submitted" }, as: :json
    assert_response :success
    proposal_rating = response_json.fetch("proposals").find { |proposal| proposal["id"] == @proposal.id }.fetch("rating")
    assert_equal "submitted", proposal_rating["status"]
    assert_equal "reject", proposal_rating["recommendation"]
  end

  test "organizer edits a submitted rating in place with a complete audit history" do
    @rubric.update!(committee_comments_enabled: true)
    organizer = sign_in_organizer("rating-editor@example.com")
    strong, weak = @rubric.rubric_levels.order(score: :desc).to_a

    post submit_api_v1_organizer_proposal_rating_path(@proposal), params: {
      rating: {
        recommendation: "accept",
        private_notes: "Original private notes",
        committee_comments: "Original committee comments",
        scores: score_params(strong)
      }
    }, as: :json
    assert_response :created
    rating_id = response_json.dig("rating", "id")

    post reopen_api_v1_organizer_proposal_rating_path(@proposal), as: :json
    assert_response :unprocessable_entity
    assert_equal "organizer_rating_reopen_forbidden", response_json.dig("error", "code")
    assert_equal "submitted", ReviewerAssignment.find_by!(proposal: @proposal, reviewer: organizer).review.reload.status

    put api_v1_organizer_proposal_rating_path(@proposal), params: {
      rating: {
        recommendation: "reject",
        private_notes: "Updated private notes",
        committee_comments: "Updated committee comments",
        scores: score_params(weak)
      }
    }, as: :json

    assert_response :success
    assert_equal rating_id, response_json.dig("rating", "id")
    assert_equal "submitted", response_json.dig("rating", "status")
    assert_equal "reject", response_json.dig("rating", "recommendation")
    assert_equal "Updated private notes", response_json.dig("rating", "private_notes")
    assert_equal "Updated committee comments", response_json.dig("rating", "committee_comments")

    review = ReviewerAssignment.find_by!(proposal: @proposal, reviewer: organizer).review
    assert review.submitted?
    assert_equal rating_id, review.id
    assert_equal [ weak.id ], review.review_scores.pluck(:rubric_level_id).uniq

    audit = AuditEvent.where(action: "review.submitted_edited", target_id: rating_id).last
    assert_equal organizer.id, audit.actor_id
    assert_equal @conference.id, audit.conference_id
    assert_equal "accept", audit.before_snapshot_json.fetch("recommendation")
    assert_equal "Original private notes", audit.before_snapshot_json.fetch("private_notes")
    assert_equal "Original committee comments", audit.before_snapshot_json.fetch("committee_comments")
    assert_equal "reject", audit.after_snapshot_json.fetch("recommendation")
    assert_equal "Updated private notes", audit.after_snapshot_json.fetch("private_notes")
    assert_equal "Updated committee comments", audit.after_snapshot_json.fetch("committee_comments")

    put api_v1_organizer_proposal_rating_path(@proposal), params: {
      rating: { recommendation: "accept", scores: { "999999" => strong.id } }
    }, as: :json
    assert_response :unprocessable_entity
    assert_equal "invalid_scores", response_json.dig("error", "code")
    assert_equal "reject", review.reload.recommendation
    assert_equal 1, AuditEvent.where(action: "review.submitted_edited", target_id: rating_id).count
  end

  test "organizer API key edits a submitted rating with complete long audit values" do
    @rubric.update!(committee_comments_enabled: true)
    organizer = sign_in_organizer("rating-key-editor@example.com")
    strong, weak = @rubric.rubric_levels.order(score: :desc).to_a
    post submit_api_v1_organizer_proposal_rating_path(@proposal), params: {
      rating: { recommendation: "accept", private_notes: "Original", committee_comments: "Original", scores: score_params(strong) }
    }, as: :json
    review = ReviewerAssignment.find_by!(proposal: @proposal, reviewer: organizer).review
    raw_token, = ApiKey.issue!(user: organizer, conference: @conference, access_level: "organizer", name: "Rating editor")
    long_private_note = "updated private note " * 300

    reset!
    put api_v1_organizer_proposal_rating_path(@proposal), params: {
      rating: { recommendation: "reject", private_notes: long_private_note, committee_comments: "Updated", scores: score_params(weak) }
    }, headers: { "Authorization" => "Bearer #{raw_token}" }, as: :json

    assert_response :success
    assert_equal "submitted", response_json.dig("rating", "status")
    audit = AuditEvent.where(action: "review.submitted_edited", target_id: review.id).last
    assert_equal organizer.id, audit.actor_id
    assert_equal long_private_note, audit.after_snapshot_json.fetch("private_notes")
    assert_not audit.snapshot_truncated?
  end

  test "submitted organizer edit rolls back when the required audit write fails" do
    organizer = sign_in_organizer("rating-audit-failure@example.com")
    strong, weak = @rubric.rubric_levels.order(score: :desc).to_a
    post submit_api_v1_organizer_proposal_rating_path(@proposal), params: {
      rating: { recommendation: "accept", private_notes: "Original", scores: score_params(strong) }
    }, as: :json
    review = ReviewerAssignment.find_by!(proposal: @proposal, reviewer: organizer).review

    original_record = AuditLog.method(:record!)
    AuditLog.define_singleton_method(:record!) { |**| raise AuditLog::WriteFailed, "audit database unavailable" }
    begin
      put api_v1_organizer_proposal_rating_path(@proposal), params: {
        rating: { recommendation: "reject", private_notes: "Changed", scores: score_params(weak) }
      }, as: :json
    ensure
      AuditLog.define_singleton_method(:record!, original_record)
    end

    assert_response :service_unavailable
    assert_equal "audit_unavailable", response_json.dig("error", "code")
    assert_equal "accept", review.reload.recommendation
    assert_equal "Original", review.private_notes
    assert_equal [ strong.id ], review.review_scores.pluck(:rubric_level_id).uniq
    assert_equal 0, AuditEvent.where(action: "review.submitted_edited", target_id: review.id).count
  end

  test "only an organizer in the current conference can edit a submitted organizer rating" do
    organizer = sign_in_organizer("rating-owner@example.com")
    post submit_api_v1_organizer_proposal_rating_path(@proposal), params: {
      rating: { recommendation: "accept", scores: score_params(@rubric.rubric_levels.first) }
    }, as: :json
    assert_response :created
    review = ReviewerAssignment.find_by!(proposal: @proposal, reviewer: organizer).review

    reset!
    second_organizer = sign_in_organizer("second-rating-organizer@example.com")
    post submit_api_v1_organizer_proposal_rating_path(@proposal), params: {
      rating: { recommendation: "reject", scores: score_params(@rubric.rubric_levels.last) }
    }, as: :json
    assert_response :created
    assert_equal "accept", review.reload.recommendation
    second_review = ReviewerAssignment.find_by!(proposal: @proposal, reviewer: second_organizer).review
    assert_equal "reject", second_review.recommendation
    assert_not_equal review.id, second_review.id

    reset!
    reviewer = sign_in_reviewer("rating-outsider@example.com")
    put api_v1_organizer_proposal_rating_path(@proposal), params: {
      rating: { recommendation: "reject", scores: score_params(@rubric.rubric_levels.last) }
    }, as: :json
    assert_response :forbidden
    assert_equal "organizer_access_required", response_json.dig("error", "code")
    assert_equal "accept", review.reload.recommendation
    assert_equal reviewer.id, User.find_by!(email: "rating-outsider@example.com").id

    other_conference = Conference.create!(name: "Other API", slug: "other-api", timezone: "Asia/Jakarta")
    other_conference.create_cfp_setting!
    other_profile = User.create!(email: "other-speaker@example.com").create_speaker_profile!(name: "Other Speaker", bio: "Bio", location: "Jakarta")
    other_proposal = other_conference.proposals.create!(speaker_profile: other_profile, title: "Other proposal")
    other_proposal.update_columns(status: "submitted", submitted_at: Time.current)

    reset!
    sign_in_organizer("rating-owner@example.com")
    put api_v1_organizer_proposal_rating_path(other_proposal), params: {
      rating: { recommendation: "reject", scores: score_params(@rubric.rubric_levels.last) }
    }, as: :json
    assert_response :not_found
    assert_equal "accept", review.reload.recommendation
  end

  private

  def create_rubric
    rubric = @conference.rubrics.build(name: "Program rubric", committee_comments_enabled: false, active: true)
    rubric.rubric_criteria.build(name: "Clarity", description: "Is it clear?", position: 0)
    rubric.rubric_criteria.build(name: "Value", description: "Is it useful?", position: 1)
    rubric.rubric_levels.build(label: "Strong", score: 4, description: "Compelling", position: 0)
    rubric.rubric_levels.build(label: "Weak", score: 1, description: "Not ready", position: 1)
    rubric.save!
    rubric
  end

  def create_submitted_proposal(email:, name:, title:)
    proposal = create_draft_proposal(email: email, name: name, title: title)
    proposal.update!(status: "submitted", submitted_at: Time.current)
    proposal
  end

  def create_draft_proposal(email:, name:, title:)
    user = User.create!(email: email)
    profile = user.create_speaker_profile!(name: name, bio: "Speaker bio", location: "Jakarta")
    @conference.proposals.create!(
      speaker_profile: profile,
      title: title,
      abstract: "A content-only abstract.",
      excerpt_summary: "Practical techniques for reliable systems.",
      audience: "Engineers",
      key_takeaways: "Practical methods",
      track: @track,
      session_format: @format,
      audience_level: @audience_level
    )
  end

  def sign_in_reviewer(email)
    user = sign_in_as(email)
    user.ensure_role!(:reviewer, @conference)
    user
  end

  def sign_in_organizer(email)
    user = sign_in_as(email)
    user.ensure_role!(:organizer, @conference)
    UserSession.last.elevate!
    user
  end

  def submit_review(assignment)
    review = assignment.create_review!(recommendation: "accept", private_notes: "Private calibration")
    assignment.rubric.rubric_criteria.each do |criterion|
      review.review_scores.create!(rubric_criterion: criterion, rubric_level: assignment.rubric.rubric_levels.first)
    end
    review.submit!
  end

  def score_params(level)
    @rubric.rubric_criteria.index_with { level.id }.transform_keys(&:id)
  end

  def sign_in_as(email)
    post session_path, params: { email: email }
    get URI.parse(EmailDelivery.last.body_snapshot).request_uri
    follow_redirect!
    User.find_by!(email: email)
  end

  def response_json
    JSON.parse(response.body)
  end
end
