class SessionFormat < ApplicationRecord
  belongs_to :conference

  after_update :refresh_linked_schedule_rails, if: :saved_change_to_default_duration_minutes?

  validates :name, presence: true
  validates :default_duration_minutes, numericality: { only_integer: true, greater_than: 0 }

  scope :active, -> { where(active: true).order(:position, :name) }

  def display_name
    return name if default_duration_minutes.blank?

    "#{name} (#{default_duration_minutes} minutes)"
  end

  private

  def refresh_linked_schedule_rails
    rail_ids = ScheduleSlot.joins(:proposal).where(proposals: { session_format_id: id }).select(:schedule_rail_id)
    ScheduleRail.where(id: rail_ids).order(:id).each(&:recalculate!)
  end
end
