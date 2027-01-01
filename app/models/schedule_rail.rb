class ScheduleRail < ApplicationRecord
  attr_accessor :starts_at_input

  belongs_to :conference
  belongs_to :schedule
  has_many :schedule_slots, -> { order(:position) }, dependent: :destroy

  before_validation :assign_default_schedule

  validates :content, :starts_at, presence: true
  validate :starts_at_uses_five_minute_step, if: -> { new_record? || will_save_change_to_starts_at? }
  validate :schedule_belongs_to_conference

  def recalculate!
    with_lock { recalculate_locked! }
  end

  def update_and_recalculate(attributes)
    with_lock do
      next false unless update(attributes)

      recalculate_locked!
      true
    end
  end

  def add_slot(attributes)
    with_lock do
      slot = schedule_slots.build(attributes)
      slot.position = (schedule_slots.maximum(:position) || -1) + 1
      slot.starts_at = starts_at
      if slot.save
        recalculate_locked!
        slot.reload
      end
      slot
    end
  end

  def update_slot(slot, attributes)
    with_lock do
      slot = schedule_slots.find(slot.id)
      next slot unless slot.update(attributes)

      recalculate_locked!
      slot.reload
    end
  end

  def destroy_slot!(slot)
    with_lock do
      schedule_slots.find(slot.id).destroy!
      normalize_positions_locked!
      recalculate_locked!
    end
  end

  def move_slot!(slot, offset)
    with_lock do
      slots = schedule_slots.reload.to_a
      current_index = slots.index { |candidate| candidate.id == slot.id }
      target_index = current_index + offset
      next false unless target_index.between?(0, slots.length - 1)

      other = slots[target_index]
      current_position = slots[current_index].position
      other_position = other.position
      slots[current_index].update_column(:position, -1)
      other.update_column(:position, current_position)
      slots[current_index].update_column(:position, other_position)
      recalculate_locked!
      true
    end
  end

  def ends_at
    slot = schedule_slots.last
    slot&.ends_at || starts_at
  end

  private

  def assign_default_schedule
    self.schedule ||= conference&.schedules&.order(:id)&.first || conference&.schedules&.create!(name: "Main schedule")
  end

  def schedule_belongs_to_conference
    return unless schedule && conference
    errors.add(:schedule, "must belong to this conference") unless schedule.conference_id == conference_id
  end

  def starts_at_uses_five_minute_step
    return if starts_at && starts_at.min.multiple_of?(5) && starts_at.sec.zero? && starts_at.nsec.zero?

    errors.add(:starts_at, "must use a five-minute step")
  end

  def recalculate_locked!
    cursor = starts_at
    updates = schedule_slots.reload.includes(proposal: :session_format).map do |slot|
      content = slot.proposal&.title || slot.content
      duration = slot.proposal&.session_format&.default_duration_minutes || slot.duration_minutes
      slot_start = cursor + slot.buffer_before_minutes.minutes
      slot.assign_attributes(content: content, duration_minutes: duration, starts_at: slot_start)
      unless slot.valid?
        raise ActiveRecord::RecordInvalid, slot
      end

      cursor = slot_start + duration.minutes + slot.buffer_after_minutes.minutes
      [ slot, content, duration, slot_start ]
    end

    updates.each do |slot, content, duration, slot_start|
      slot.update_columns(content: content, duration_minutes: duration, starts_at: slot_start, updated_at: Time.current)
    end
  end

  def normalize_positions_locked!
    schedule_slots.reload.each_with_index { |slot, index| slot.update_column(:position, index) }
  end
end
