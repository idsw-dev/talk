module Organizer
  class ScheduleSlotsController < BaseController
    before_action :load_schedule_rail
    before_action :load_schedule_slot, only: %i[show edit update destroy move_up move_down]
    before_action :load_accepted_talks, only: %i[new create edit update]

    def show
      redirect_to organizer_schedule_rail_path(@schedule_rail)
    end

    def new
      @schedule_slot = @schedule_rail.schedule_slots.build(starts_at: @schedule_rail.starts_at, duration_minutes: 30)
    end

    def create
      @schedule_slot = @schedule_rail.add_slot(schedule_slot_params)
      if @schedule_slot.persisted?
        redirect_to organizer_schedule_rail_path(@schedule_rail), notice: "Agenda item added and times recalculated."
      else
        render :new, status: :unprocessable_entity
      end
    end

    def edit
    end

    def update
      @schedule_slot = @schedule_rail.update_slot(@schedule_slot, schedule_slot_params)
      if @schedule_slot.errors.empty?
        redirect_to organizer_schedule_rail_path(@schedule_rail), notice: "Agenda item updated and times recalculated."
      else
        render :edit, status: :unprocessable_entity
      end
    end

    def destroy
      @schedule_rail.destroy_slot!(@schedule_slot)
      redirect_to organizer_schedule_rail_path(@schedule_rail), notice: "Agenda item deleted and times recalculated."
    end

    def move_up
      move_by(-1)
    end

    def move_down
      move_by(1)
    end

    private

    def load_schedule_rail
      @schedule_rail = current_conference.schedule_rails.find(params[:schedule_rail_id])
    end

    def load_schedule_slot
      @schedule_slot = @schedule_rail.schedule_slots.find(params[:id])
    end

    def load_accepted_talks
      @accepted_talks = current_conference.proposals.accepted_for_agenda.includes(:session_format).order(:title, :id).to_a
      @assigned_talk_ids = ScheduleSlot.joins(:schedule_rail)
        .where(schedule_rails: { conference_id: current_conference.id }).distinct.pluck(:proposal_id)
      @accepted_talks = @accepted_talks.partition { |talk| !@assigned_talk_ids.include?(talk.id) }.flatten
    end

    def schedule_slot_params
      params.require(:schedule_slot).permit(:proposal_id, :content, :duration_minutes, :buffer_before_minutes, :buffer_after_minutes)
    end

    def move_by(offset)
      @schedule_rail.move_slot!(@schedule_slot, offset)
      redirect_to organizer_schedule_rail_path(@schedule_rail), notice: "Agenda order updated and times recalculated."
    end
  end
end
