class CustomQuestion < ApplicationRecord
  TYPES = %w[short_text long_text single_select multi_select checkbox url].freeze
  VISIBILITIES = %w[reviewer_visible organizer_only post_shortlist_only].freeze

  belongs_to :conference
  has_many :custom_question_options, -> { order(:position) }, dependent: :destroy
  has_many :proposal_answers, dependent: :destroy

  serialize :settings_json, coder: JSON

  validates :label, presence: true
  validates :question_type, inclusion: { in: TYPES }
  validates :visibility, inclusion: { in: VISIBILITIES }
  validate :select_questions_have_options, if: :active?

  scope :active, -> { where(active: true).order(:position, :created_at) }
  scope :required, -> { where(required: true) }

  def select_question?
    question_type.in?(%w[single_select multi_select])
  end

  def answered?
    proposal_answers.exists?
  end

  def editable_type_and_options?
    !answered?
  end

  private

  def select_questions_have_options
    return unless select_question?
    active_options = custom_question_options.reject { |option| option.marked_for_destruction? || !option.active? }
    return if active_options.any?

    errors.add(:base, "Select questions need at least one option")
  end
end
