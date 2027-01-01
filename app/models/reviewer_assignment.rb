class ReviewerAssignment < ApplicationRecord
  STATUSES = %w[assigned in_progress submitted conflicted].freeze

  belongs_to :conference
  belongs_to :proposal
  belongs_to :reviewer, class_name: "User"
  belongs_to :rubric
  belongs_to :assigned_by, class_name: "User", optional: true
  has_one :review, dependent: :destroy

  validates :status, inclusion: { in: STATUSES }
  validates :proposal_id, uniqueness: { scope: :reviewer_id }
  validates :conflict_reason, presence: true, if: -> { status == "conflicted" }
  validate :records_share_conference
  validate :reviewer_has_role
  validate :proposal_is_submitted

  before_destroy :preserve_submitted_review, prepend: true

  def self.open_pool_for(conference:, reviewer:)
    rubric = conference.active_rubric
    return none unless rubric

    conference.reviewer_assignments
      .where(reviewer: reviewer, proposal_id: conference.proposals.submitted.select(:id))
      .includes(
        :review,
        proposal: [
          :track,
          :session_format,
          :audience_level,
          { reviewer_assignments: { review: { review_scores: [ :rubric_criterion, :rubric_level ] } } }
        ]
      )
      .joins(:proposal)
      .order("proposals.title")
  end

  def start!
    proposal.with_lock do
      lock!
      reload
      return if status == "in_progress"
      raise ActiveRecord::RecordInvalid, self unless status == "assigned"
      unless proposal.submitted?
        errors.add(:proposal, "must remain submitted before review can begin")
        raise ActiveRecord::RecordInvalid, self
      end

      update!(status: "in_progress", started_at: Time.current)
    end
  end

  def declare_conflict!(reason:)
    raise ActiveRecord::RecordInvalid, self if status == "submitted"

    transaction do
      review&.destroy!
      update!(status: "conflicted", conflicted_at: Time.current, conflict_reason: reason)
    end
  end

  def reopen_review!
    proposal.with_lock do
      lock!
      reload
      review = self.review || raise(ActiveRecord::RecordNotFound)
      raise ActiveRecord::RecordInvalid, self unless status == "submitted" && review.submitted?
      raise ActiveRecord::RecordInvalid, self if organizer_owned_rating?

      review.reopen!
    end
  end

  def unsubmitted_review?
    status == "in_progress" && review.present? && !review.submitted?
  end

  def edited_review_pending?
    status == "in_progress" && review.present? && review.edited_after_submission?
  end

  def organizer_owned_rating?
    reviewer.role?(:organizer, conference) || reviewer.role?(:owner, conference)
  end

  private

  def records_share_conference
    errors.add(:proposal, "must belong to the assignment conference") if proposal && proposal.conference_id != conference_id
    errors.add(:rubric, "must belong to the assignment conference") if rubric && rubric.conference_id != conference_id
  end

  def reviewer_has_role
    return unless reviewer && conference
    allowed_roles = %w[reviewer organizer owner]
    return if reviewer.user_roles.where(conference: conference, role: allowed_roles).exists?

    errors.add(:reviewer, "must have a reviewer or organizer role")
  end

  def proposal_is_submitted
    errors.add(:proposal, "must be submitted before review") if proposal && !proposal.submitted?
  end

  def preserve_submitted_review
    throw :abort if status == "submitted"
  end
end
