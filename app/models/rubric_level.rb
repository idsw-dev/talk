class RubricLevel < ApplicationRecord
  belongs_to :rubric
  has_many :review_scores, dependent: :restrict_with_error

  validates :label, presence: true
  validates :score, numericality: { only_integer: true }, uniqueness: { scope: :rubric_id }
end
