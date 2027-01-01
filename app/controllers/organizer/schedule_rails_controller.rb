module Organizer
  class ScheduleRailsController < BaseController
    before_action :load_schedule_rail, only: %i[show edit update destroy]

    def index
      @schedule_rails = current_conference.schedule_rails.includes(schedule_slots: { proposal: [ :session_format, :speaker_profile ] })
    end

    def show
      @schedule_slots = @schedule_rail.schedule_slots.includes(proposal: [ :session_format, :speaker_profile ])
    end

    def new
      @schedule_rail = current_conference.schedule_rails.build
    end

    def create
      @schedule_rail = current_conference.schedule_rails.build(schedule_rail_params)
      starts_at = parse_starts_at
      @schedule_rail.starts_at = starts_at
      if starts_at && @schedule_rail.save
        redirect_to organizer_schedule_rail_path(@schedule_rail), notice: "Schedule rail created."
      else
        render :new, status: :unprocessable_entity
      end
    end

    def edit
    end

    def update
      starts_at = parse_starts_at
      if starts_at && @schedule_rail.update_and_recalculate(schedule_rail_params.merge(starts_at: starts_at))
        redirect_to organizer_schedule_rail_path(@schedule_rail), notice: "Schedule rail updated and times recalculated."
      else
        render :edit, status: :unprocessable_entity
      end
    end

    def destroy
      @schedule_rail.destroy!
      redirect_to organizer_schedule_rails_path, notice: "Schedule rail deleted."
    end

    private

    def load_schedule_rail
      @schedule_rail = current_conference.schedule_rails.find(params[:id])
    end

    def schedule_rail_params
      params.require(:schedule_rail).permit(:content)
    end

    def parse_starts_at
      value = params.dig(:schedule_rail, :starts_at).to_s
      @schedule_rail.starts_at_input = value
      if value.blank?
        @schedule_rail.errors.add(:starts_at, "can't be blank")
        return
      end

      conference_zone.parse(value).tap do |parsed|
        raise ArgumentError unless parsed
      end
    rescue ArgumentError
      @schedule_rail.errors.add(:starts_at, "is not a valid date and time")
      nil
    end

    def conference_zone
      ActiveSupport::TimeZone[current_conference.timezone] || Time.zone
    end
  end
end
