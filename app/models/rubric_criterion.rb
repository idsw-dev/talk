class RubricCriterion < ApplicationRecord
  self.table_name = "rubric_criteria"

  belongs_to :rubric, inverse_of: :rubric_criteria
  has_many :review_scores, dependent: :restrict_with_error

  validates :name, presence: true
end
