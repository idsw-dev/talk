class ReviewWriter
  class InvalidScores < StandardError
    attr_reader :details

    def initialize(details)
      @details = details
      super("Scores must use active criteria and levels from the assignment rubric")
    end
  end

  Result = Data.define(:review, :created, :resubmitted, :submitted_edit)

  def initialize(assignment:, attributes:, scores:, allow_submitted_edit: false)
    @assignment = assignment
    @attributes = attributes
    @scores = scores.to_h.stringify_keys
    @allow_submitted_edit = allow_submitted_edit
  end

  def call!(submit: false, after_submitted_edit: nil)
    result = nil
    ActiveRecord::Base.transaction do
      assignment.proposal.lock!
      assignment.lock!
      assignment.reload
      ensure_assignment_is_reviewable!

      review = assignment.review || assignment.build_review
      created = review.new_record?
      submitted_edit = review.persisted? && review.submitted?
      resubmitted = submit && review.persisted? && review.submitted_at.present? && !submitted_edit
      score_records = validated_score_records(review)
      save_review_and_scores(review, score_records, submitted_edit: submitted_edit)
      if submitted_edit
        # The record stays submitted. This preserves its identity and state.
      elsif submit
        review.submit!
      else
        assignment.start!
      end

      after_submitted_edit.call(review) if submitted_edit && after_submitted_edit
      result = Result.new(review: review, created: created, resubmitted: resubmitted, submitted_edit: submitted_edit)
    end
    result
  end

  private

  attr_reader :assignment, :attributes, :scores

  def allow_submitted_edit?
    @allow_submitted_edit
  end

  def ensure_assignment_is_reviewable!
    if assignment.status == "submitted" && assignment.review&.submitted? && allow_submitted_edit?
      return
    end

    if assignment.status.in?(%w[conflicted submitted])
      message = assignment.status == "submitted" ? "Submitted reviews are immutable" : "Conflicted assignments cannot be rated"
      assignment.errors.add(:base, message)
      raise ActiveRecord::RecordInvalid, assignment
    end

    return if assignment.proposal.submitted?

    assignment.errors.add(:proposal, "is no longer available for review")
    raise ActiveRecord::RecordInvalid, assignment
  end

  def save_review_and_scores(review, score_records, submitted_edit:)
    writer = lambda do
      review.assign_attributes(attributes)
      review.status = "draft" unless submitted_edit
      review.save!
      score_records.each(&:save!)
    end

    submitted_edit ? review.with_submitted_edit_permission(&writer) : writer.call
  end

  def validated_score_records(review)
    criteria = assignment.rubric.rubric_criteria.where(active: true).index_by { |criterion| criterion.id.to_s }
    levels = assignment.rubric.rubric_levels.index_by { |level| level.id.to_s }
    details = {}

    records = scores.filter_map do |criterion_id, level_id|
      criterion = criteria[criterion_id]
      level = levels[level_id.to_s]
      details[criterion_id] = "is not an active criterion for this rubric" unless criterion
      details[criterion_id] = "level is not part of this rubric" if criterion && !level
      next unless criterion && level

      review.review_scores.find_or_initialize_by(rubric_criterion: criterion).tap do |score|
        score.rubric_level = level
      end
    end

    raise InvalidScores, details if details.any?

    records
  end
end
