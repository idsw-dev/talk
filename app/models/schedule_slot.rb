class ScheduleSlot < ApplicationRecord
  belongs_to :schedule_rail
  belongs_to :proposal, optional: true

  delegate :conference, to: :schedule_rail

  before_validation :inherit_talk_details

  validates :proposal, presence: true, if: -> { proposal_id.present? }
  validates :content, :starts_at, presence: true
  validates :position, numericality: { only_integer: true, greater_than_or_equal_to: 0 }, uniqueness: { scope: :schedule_rail_id }
  validates :duration_minutes, numericality: { only_integer: true }, if: :timing_validation_required?
  validates :buffer_before_minutes, :buffer_after_minutes, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  validate :proposal_is_accepted
  validate :proposal_belongs_to_conference
  validate :five_minute_timing, if: :timing_validation_required?

  def ends_at
    starts_at + duration_minutes.minutes
  end

  def linked_talk?
    proposal.present?
  end

  def legacy_timing?
    duration_minutes.to_i < 5 ||
      !duration_minutes.to_i.multiple_of?(5) ||
      !buffer_before_minutes.to_i.multiple_of?(5) ||
      !buffer_after_minutes.to_i.multiple_of?(5)
  end

  def legacy_talk_link?
    persisted? && !will_save_change_to_proposal_id? && proposal.present? &&
      !Proposal.accepted_for_agenda.exists?(id: proposal_id)
  end

  private

  def inherit_talk_details
    return unless proposal

    self.content = proposal.title
    self.duration_minutes = proposal.session_format&.default_duration_minutes
  end

  def proposal_is_accepted
    return unless proposal
    return if legacy_talk_link?
    return if Proposal.accepted_for_agenda.exists?(id: proposal_id)

    errors.add(:proposal, "must be an accepted submitted talk")
  end

  def proposal_belongs_to_conference
    return unless proposal && schedule_rail
    return if proposal.conference_id == schedule_rail.conference_id

    errors.add(:proposal, "must belong to this conference")
  end

  def timing_validation_required?
    new_record? || will_save_change_to_duration_minutes? || will_save_change_to_buffer_before_minutes? || will_save_change_to_buffer_after_minutes?
  end

  def five_minute_timing
    errors.add(:duration_minutes, "must be at least five minutes") if duration_minutes.to_i < 5
    errors.add(:duration_minutes, "must use five-minute steps") unless duration_minutes.to_i.multiple_of?(5)
    %i[buffer_before_minutes buffer_after_minutes].each do |attribute|
      errors.add(attribute, "must use five-minute steps") unless public_send(attribute).to_i.multiple_of?(5)
    end
  end
end
