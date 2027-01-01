require "test_helper"

class ProposalReviewCommentTest < ActiveSupport::TestCase
  setup do
    Conference.destroy_all
    @conference = Conference.create!(name: "Review comments", slug: "review-comments", timezone: "Asia/Jakarta")
    speaker = User.create!(email: "comment-speaker@example.com")
    profile = speaker.create_speaker_profile!(name: "Comment Speaker")
    @proposal = @conference.proposals.create!(speaker_profile: profile, title: "A reviewed proposal")
    @proposal.update_columns(status: "submitted", submitted_at: Time.current)
    @reviewer = User.create!(email: "authorized-reviewer@example.com")
    @reviewer.ensure_role!(:reviewer, @conference)
  end

  test "accepts a trimmed comment from a review participant" do
    comment = @conference.proposal_review_comments.create!(proposal: @proposal, author: @reviewer, body: "  Shared committee context.  ")

    assert_equal "Shared committee context.", comment.body
  end

  test "rejects blank or oversized comments" do
    blank = @conference.proposal_review_comments.new(proposal: @proposal, author: @reviewer, body: "   ")
    oversized = @conference.proposal_review_comments.new(proposal: @proposal, author: @reviewer, body: "a" * 2_001)

    assert_not blank.valid?
    assert_includes blank.errors[:body], "can't be blank"
    assert_not oversized.valid?
    assert_includes oversized.errors[:body], "is too long (maximum is 2000 characters)"
  end

  test "rejects an author without review access and a proposal from another conference" do
    speaker_only = User.create!(email: "speaker-only-commenter@example.com")
    other_conference = Conference.create!(name: "Other", slug: "other-review-comments", timezone: "Asia/Jakarta")
    comment = @conference.proposal_review_comments.new(proposal: @proposal, author: speaker_only, body: "Should not persist")

    assert_not comment.valid?
    assert_includes comment.errors[:author], "must have review access to the comment conference"

    comment.author = @reviewer
    comment.conference = other_conference
    assert_not comment.valid?
    assert_includes comment.errors[:proposal], "must belong to the comment conference"
  end
end
