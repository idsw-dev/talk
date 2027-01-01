class Proposal < ApplicationRecord
  STATUSES = %w[draft submitted withdrawn].freeze
  DECISIONS = %w[pending accepted rejected].freeze

  belongs_to :conference
  belongs_to :speaker_profile
  belongs_to :session_format, optional: true
  belongs_to :track, optional: true
  belongs_to :audience_level, optional: true

  has_many :proposal_links, -> { order(:position) }, dependent: :destroy
  has_many :proposal_taggings, dependent: :destroy
  has_many :proposal_tags, through: :proposal_taggings
  has_many :co_speakers, -> { order(:position) }, dependent: :destroy
  has_many :proposal_answers, dependent: :destroy
  has_many :reviewer_assignments, dependent: :destroy
  has_many :reviews, through: :reviewer_assignments
  has_many :proposal_review_comments, dependent: :destroy
  has_many :schedule_slots, dependent: :nullify
  has_many :talk_invitations, dependent: :destroy
  has_many :email_deliveries, as: :deliverable, dependent: :nullify

  accepts_nested_attributes_for :proposal_links, allow_destroy: true, reject_if: ->(attrs) { attrs["url"].blank? && attrs["label"].blank? }
  accepts_nested_attributes_for :co_speakers, allow_destroy: true, reject_if: ->(attrs) { attrs.values_at("name", "email", "bio", "affiliation").all?(&:blank?) }

  validates :status, inclusion: { in: STATUSES }
  validates :decision, inclusion: { in: DECISIONS }
  validates :excerpt_summary, length: { maximum: 160 }
  validate :maximum_links
  validate :submission_requirements, if: :submitted?

  after_save :provision_review_pool, if: :just_submitted?
  after_update :refresh_linked_schedule_rails, if: -> { saved_change_to_title? || saved_change_to_session_format_id? }

  scope :submitted, -> { where(status: "submitted") }
  scope :accepted_for_agenda, -> { submitted.where(decision: "accepted") }
  scope :reviewed, -> { submitted.joins(reviewer_assignments: :review).where(reviews: { status: "submitted" }).distinct }

  def shortlist!
    update!(review_state: "shortlisted", shortlisted_at: Time.current)
  end

  def reveal_identity!
    update!(identity_revealed_at: Time.current)
  end

  def decide!(decision)
    raise ArgumentError, "Unknown decision" unless decision.in?(DECISIONS - [ "pending" ])

    TalkAuthorDispatchGate.synchronize(self) do
      with_lock do
        talk_invitations.where(confirmed_at: nil, invalidated_at: nil).find_each(&:invalidate!) if self.decision != decision
        update_columns(decision: decision, decided_at: Time.current, updated_at: Time.current)
      end
    end
  end

  def author_accepted_submissions
    conference.proposals.submitted.joins(:speaker_profile)
      .where(decision: "accepted", speaker_profiles: { user_id: speaker_profile.user_id })
      .where.not(id: id).order(:title, :id)
  end

  def latest_talk_invitation
    talk_invitations.max_by { |invitation| [ invitation.created_at, invitation.id ] }
  end

  def invitation_response_label
    latest_talk_invitation&.response_label
  end

  def identity_revealed?
    identity_revealed_at.present?
  end

  def submitted?
    status == "submitted"
  end

  def draft?
    status == "draft"
  end

  def ready_to_submit?
    draft? && missing_submission_fields.empty?
  end

  def decided?
    decision.in?(%w[accepted rejected])
  end

  def author_state
    return "decided" if decided?
    return "editable_draft" if draft?
    return "under_review" if submitted? && review_started?
    return "submitted" if submitted?

    "withdrawn"
  end

  def editable_by_speaker?
    author_state == "editable_draft"
  end

  def retractable_to_edit?
    author_state == "submitted"
  end

  def review_started?
    reviewer_assignments.where(status: %w[in_progress submitted]).exists? ||
      reviewer_assignments.joins(:review).exists?
  end

  def author_edit_lock_message
    case author_state
    when "decided"
      "The organizer has #{decision} this talk. It can no longer be edited or retracted."
    when "submitted"
      "This proposal is submitted. Select Retract to Edit before changing it."
    when "under_review"
      "This proposal is under review and can no longer be retracted or edited because a reviewer has begun a review."
    else
      "This proposal was withdrawn under earlier rules and cannot be edited."
    end
  end

  def deletable_by_speaker?
    draft? && !decided?
  end

  def submit!
    self.status = "submitted"
    self.submitted_at ||= Time.current
    save!
  end

  def retract_to_edit!
    with_lock do
      raise ActiveRecord::RecordInvalid, self unless retractable_to_edit?

      update!(status: "draft", withdrawn_at: Time.current)
    end
  end

  def missing_submission_fields
    missing = []
    missing << "speaker profile" unless speaker_profile.complete_for_submission?
    missing << "title" if title.blank? || title == "Untitled proposal"
    missing << "abstract" if abstract.blank?
    missing << "excerpt summary" if excerpt_summary.blank?
    missing << "format" if session_format.blank?
    missing << "track" if track.blank?
    missing << "audience level" if audience_level.blank?
    missing << "audience" if audience.blank?
    missing << "key takeaways" if key_takeaways.blank?

    conference.custom_questions.active.required.find_each do |question|
      answer = answer_for(question)
      missing << question.label unless answer&.answered?
    end

    missing
  end

  def answer_for(question)
    proposal_answers.detect { |answer| answer.custom_question_id == question.id } ||
      proposal_answers.find_by(custom_question: question)
  end

  private

  def just_submitted?
    saved_change_to_status? && submitted?
  end

  def provision_review_pool
    ReviewPoolProvisioner.for_proposal!(proposal: self)
  end

  def refresh_linked_schedule_rails
    ScheduleRail.where(id: schedule_slots.select(:schedule_rail_id)).order(:id).each(&:recalculate!)
  end

  def maximum_links
    active_links = proposal_links.reject(&:marked_for_destruction?)
    errors.add(:proposal_links, "are limited to 5") if active_links.length > 5
  end

  def submission_requirements
    missing_submission_fields.each do |field|
      errors.add(:base, "#{field.humanize} is required before submission")
    end
  end
end
