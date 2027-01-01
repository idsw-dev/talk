class Rubric < ApplicationRecord
  belongs_to :conference
  has_many :rubric_criteria, -> { order(:position) }, class_name: "RubricCriterion", foreign_key: :rubric_id, inverse_of: :rubric, dependent: :destroy
  has_many :rubric_levels, -> { order(score: :desc) }, dependent: :destroy
  has_many :reviewer_assignments, dependent: :restrict_with_error

  validates :name, presence: true
  validate :complete_when_active

  after_create :provision_review_pool, if: :active?
  after_update :provision_review_pool, if: -> { active? && saved_change_to_active? }

  scope :active, -> { where(active: true) }

  def used?
    reviewer_assignments.exists?
  end

  private

  def provision_review_pool
    ReviewPoolProvisioner.for_conference!(conference: conference, rubric: self)
  end

  def complete_when_active
    return unless active?
    errors.add(:base, "Active rubric needs at least one criterion") if rubric_criteria.reject(&:marked_for_destruction?).none?(&:active?)
    errors.add(:base, "Active rubric needs at least two levels") if rubric_levels.reject(&:marked_for_destruction?).size < 2
  end
end
