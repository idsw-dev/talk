class Review < ApplicationRecord
  STATUSES = %w[draft submitted].freeze
  RECOMMENDATIONS = %w[accept lean_accept discuss lean_reject reject].freeze

  belongs_to :reviewer_assignment
  has_many :review_scores, dependent: :destroy

  validates :status, inclusion: { in: STATUSES }
  validates :recommendation, inclusion: { in: RECOMMENDATIONS }, allow_blank: true
  validate :submission_complete, if: :submitted?
  validate :committee_comments_allowed
  validate :preserve_submitted_review, on: :update
  before_destroy :preserve_submitted_destroy, prepend: true

  delegate :rubric, :reviewer, :proposal, :conference, to: :reviewer_assignment

  def submitted?
    status == "submitted"
  end

  # A reopened review keeps its first submitted_at, so a draft with that
  # timestamp is an edit that has not been submitted again.
  def edited_after_submission?
    !submitted? && submitted_at.present?
  end

  def submit!
    self.status = "submitted"
    self.submitted_at = Time.current
    transaction do
      save!
      reviewer_assignment.update!(status: "submitted")
    end
  end

  def reopen!
    self.reopening = true
    transaction do
      update!(status: "draft")
      reviewer_assignment.update!(status: "in_progress")
    end
  ensure
    self.reopening = false
  end

  def submission_snapshot
    {
      status: status,
      submitted_at: submitted_at,
      recommendation: recommendation,
      private_notes_length: private_notes.to_s.length,
      committee_comments_length: committee_comments.to_s.length,
      scores: review_scores.includes(:rubric_criterion, :rubric_level).order(:rubric_criterion_id).map do |score|
        {
          criterion_id: score.rubric_criterion_id,
          criterion: score.rubric_criterion.name,
          level_id: score.rubric_level_id,
          level: score.rubric_level.label,
          value: score.rubric_level.score
        }
      end
    }
  end

  # This snapshot is for privileged organizer corrections. Unlike the general
  # submission snapshot, it records the complete internal notes so the audit
  # trail can show exactly what an organizer changed.
  def submitted_edit_snapshot
    {
      status: status,
      submitted_at: submitted_at,
      recommendation: recommendation,
      private_notes: private_notes,
      committee_comments: committee_comments,
      scores: review_scores.includes(:rubric_criterion, :rubric_level).order(:rubric_criterion_id).map do |score|
        {
          criterion_id: score.rubric_criterion_id,
          criterion: score.rubric_criterion.name,
          level_id: score.rubric_level_id,
          level: score.rubric_level.label,
          value: score.rubric_level.score
        }
      end
    }
  end

  def with_submitted_edit_permission
    self.editing_submitted = true
    yield
  ensure
    self.editing_submitted = false
  end

  def editing_submitted?
    @editing_submitted || false
  end

  def average_score
    scores = review_scores.loaded? ? review_scores : review_scores.includes(:rubric_level)
    values = scores.map { |score| score.rubric_level.score }
    values.sum.fdiv(values.size) if values.any?
  end

  private

  def submission_complete
    errors.add(:recommendation, "is required") if recommendation.blank?
    expected_ids = rubric.rubric_criteria.where(active: true).ids.sort
    actual_ids = review_scores.map(&:rubric_criterion_id).sort
    errors.add(:review_scores, "must include every active criterion") unless actual_ids == expected_ids
  end

  def committee_comments_allowed
    return if committee_comments.blank? || rubric.committee_comments_enabled?
    errors.add(:committee_comments, "are disabled for this rubric")
  end

  def preserve_submitted_review
    return unless status_in_database == "submitted" && has_changes_to_save? && !reopening && !editing_submitted?
    errors.add(:base, "Submitted reviews are immutable")
  end

  def preserve_submitted_destroy
    throw :abort if submitted?
  end

  def reopening
    @reopening || false
  end

  attr_writer :reopening
  attr_writer :editing_submitted
end
