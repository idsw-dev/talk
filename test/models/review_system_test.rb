require "test_helper"

class ReviewSystemTest < ActiveSupport::TestCase
  setup do
    @conference = Conference.create!(name: "Review Conf", slug: "review-conf-#{SecureRandom.hex(4)}", timezone: "Asia/Jakarta")
    @reviewer = User.create!(email: "reviewer-#{SecureRandom.hex(4)}@example.com")
    @reviewer.ensure_role!(:reviewer, @conference)
    speaker = User.create!(email: "speaker-#{SecureRandom.hex(4)}@example.com").ensure_speaker_profile!
    @proposal = @conference.proposals.create!(speaker_profile: speaker, title: "Blind proposal")
    @proposal.update_columns(status: "submitted", submitted_at: Time.current)
    @rubric = build_rubric(@conference)
    @assignment = @conference.reviewer_assignments.find_by!(proposal: @proposal, reviewer: @reviewer)
  end

  test "assignment requires reviewer role and records from one conference" do
    outsider = User.create!(email: "outsider-#{SecureRandom.hex(4)}@example.com")
    other_conference = Conference.create!(name: "Other", slug: "other-#{SecureRandom.hex(4)}", timezone: "UTC")
    other_rubric = build_rubric(other_conference)

    assignment = @conference.reviewer_assignments.build(proposal: @proposal, reviewer: outsider, rubric: other_rubric)

    assert_not assignment.valid?
    assert_includes assignment.errors[:reviewer], "must have a reviewer or organizer role"
    assert_includes assignment.errors[:rubric], "must belong to the assignment conference"
  end

  test "organizers can own review records" do
    organizer = User.create!(email: "organizer-reviewer-#{SecureRandom.hex(4)}@example.com")
    organizer.ensure_role!(:organizer, @conference)

    assignment = @conference.reviewer_assignments.find_by!(proposal: @proposal, reviewer: organizer)

    assert assignment.valid?
  end

  test "submitted review requires every criterion and a recommendation" do
    review = @assignment.build_review
    review.save!
    first_criterion = @rubric.rubric_criteria.first
    level = @rubric.rubric_levels.first
    review.review_scores.create!(rubric_criterion: first_criterion, rubric_level: level)

    assert_raises(ActiveRecord::RecordInvalid) { review.submit! }
    assert_includes review.errors[:recommendation], "is required"
    assert_includes review.errors[:review_scores], "must include every active criterion"

    review.recommendation = "accept"
    @rubric.rubric_criteria.where.not(id: first_criterion.id).each do |criterion|
      review.review_scores.create!(rubric_criterion: criterion, rubric_level: level)
    end
    review.submit!

    assert review.submitted?
    assert_equal "submitted", @assignment.reload.status
    assert_not review.update(private_notes: "Changed after submit")
    assert_not review.review_scores.first.update(rubric_level: @rubric.rubric_levels.last)
    assert_not @assignment.destroy
  end

  test "conflict removes an unsubmitted draft and becomes terminal" do
    @assignment.create_review!(private_notes: "Recognized the speaker")

    @assignment.declare_conflict!(reason: "Current colleague")

    assert_equal "conflicted", @assignment.reload.status
    assert_equal "Current colleague", @assignment.conflict_reason
    assert_nil @assignment.review
  end

  test "proposal author states lock editing after a reviewer starts or saves a review" do
    assert_equal "submitted", @proposal.author_state
    assert @proposal.retractable_to_edit?

    @assignment.start!

    assert_equal "under_review", @proposal.reload.author_state
    assert_not @proposal.retractable_to_edit?
    assert_includes @proposal.author_edit_lock_message, "reviewer has begun a review"
  end

  test "a legacy withdrawn proposal stays non-editable" do
    @proposal.update_column(:status, "withdrawn")

    assert_equal "withdrawn", @proposal.author_state
    assert_not @proposal.editable_by_speaker?
    assert_not @proposal.retractable_to_edit?
  end

  test "a reviewer cannot begin after a proposal returns to draft" do
    @proposal.retract_to_edit!

    assert_raises(ActiveRecord::RecordInvalid) { @assignment.start! }
    assert_equal "assigned", @assignment.reload.status
  end

  test "scores cannot mix criteria or levels from another rubric" do
    other = Conference.create!(name: "Other", slug: "score-other-#{SecureRandom.hex(4)}", timezone: "UTC")
    other_rubric = build_rubric(other)
    review = @assignment.create_review!
    score = review.review_scores.build(rubric_criterion: other_rubric.rubric_criteria.first, rubric_level: other_rubric.rubric_levels.first)

    assert_not score.valid?
    assert score.errors.any?
  end

  private

  def build_rubric(conference)
    rubric = conference.rubrics.build(name: "Review rubric")
    rubric.rubric_criteria.build(name: "Clarity", position: 0)
    rubric.rubric_criteria.build(name: "Value", position: 1)
    rubric.rubric_levels.build(label: "Strong", score: 4, position: 0)
    rubric.rubric_levels.build(label: "Weak", score: 1, position: 1)
    rubric.save!
    rubric
  end
end
