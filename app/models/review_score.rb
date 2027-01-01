class ReviewScore < ApplicationRecord
  belongs_to :review
  belongs_to :rubric_criterion, class_name: "RubricCriterion", foreign_key: :rubric_criterion_id
  belongs_to :rubric_level

  validates :rubric_criterion_id, uniqueness: { scope: :review_id }
  validate :same_rubric
  validate :review_is_editable
  before_destroy :review_is_destroyable

  private

  def same_rubric
    return unless review && rubric_criterion && rubric_level
    rubric_id = review.rubric.id
    errors.add(:rubric_criterion, "must belong to the review rubric") unless rubric_criterion.rubric_id == rubric_id
    errors.add(:rubric_level, "must belong to the review rubric") unless rubric_level.rubric_id == rubric_id
  end

  def review_is_editable
    errors.add(:review, "has already been submitted") if review&.persisted? && review.status_in_database == "submitted" && !review.editing_submitted?
  end

  def review_is_destroyable
    throw :abort if review&.persisted? && review.status_in_database == "submitted" && !review.editing_submitted?
  end
end
