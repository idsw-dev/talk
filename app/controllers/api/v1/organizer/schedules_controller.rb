module Api
  module V1
    module Organizer
      class SchedulesController < BaseController
        before_action :require_api_organizer!
        before_action :load_schedule, only: %i[show update destroy]

        def index
          render json: { schedules: current_conference.schedules.order(:id).map { |schedule| schedule_json(schedule) } }
        end

        def show
          render json: { schedule: schedule_json(@schedule, include_rails: true) }
        end

        def create
          schedule = current_conference.schedules.create(schedule_params)
          return render_invalid(schedule) unless schedule.persisted?

          render json: { schedule: schedule_json(schedule) }, status: :created
        end

        def update
          return render_invalid(@schedule) unless @schedule.update(schedule_params)

          render json: { schedule: schedule_json(@schedule) }
        end

        def destroy
          @schedule.destroy!
          head :no_content
        end

        private

        def load_schedule = @schedule = current_conference.schedules.find(params[:id])
        def schedule_params = params.require(:schedule).permit(:name)

        def schedule_json(schedule, include_rails: false)
          result = { id: schedule.id, name: schedule.name }
          result[:rails] = schedule.schedule_rails.order(:starts_at, :id).map { |rail| rail_json(rail, include_items: true) } if include_rails
          result
        end

        def rail_json(rail, include_items: false)
          result = { id: rail.id, schedule_id: rail.schedule_id, name: rail.content, starts_at: rail.starts_at.iso8601 }
          result[:items] = rail.schedule_slots.map { |slot| item_json(slot) } if include_items
          result
        end

        def item_json(slot)
          { id: slot.id, rail_id: slot.schedule_rail_id, position: slot.position, title: slot.content, starts_at: slot.starts_at.iso8601, ends_at: slot.ends_at.iso8601, duration_minutes: slot.duration_minutes, buffer_before_minutes: slot.buffer_before_minutes, buffer_after_minutes: slot.buffer_after_minutes, proposal_id: slot.proposal_id }
        end

        def render_invalid(record)
          render_error(:unprocessable_entity, "invalid_schedule", "The schedule is invalid.", details: record.errors.to_hash(true))
        end
      end
    end
  end
end
