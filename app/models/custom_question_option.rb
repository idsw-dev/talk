class CustomQuestionOption < ApplicationRecord
  belongs_to :custom_question

  validates :label, :value, presence: true
  validates :value, uniqueness: { scope: :custom_question_id }

  before_validation :default_value

  scope :active, -> { where(active: true).order(:position, :label) }

  private

  def default_value
    self.value = label.to_s.parameterize if value.blank? && label.present?
  end
end
