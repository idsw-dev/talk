module Api
  module V1
    module Organizer
      class ScheduleRailsController < SchedulesController
        skip_before_action :load_schedule
        before_action :load_parent_schedule
        before_action :load_rail, only: %i[show update destroy]

        def index = render json: { rails: @schedule.schedule_rails.order(:starts_at, :id).map { |rail| rail_json(rail) } }
        def show = render json: { rail: rail_json(@rail, include_items: true) }
        def create
          rail = @schedule.schedule_rails.build(rail_params.merge(conference: current_conference))
          rail.starts_at = parse_time(params.dig(:rail, :starts_at))
          return render_invalid(rail) unless rail.starts_at && rail.save
          render json: { rail: rail_json(rail) }, status: :created
        end
        def update
          attributes = rail_params
          if params.dig(:rail, :starts_at)
            attributes[:starts_at] = parse_time(params.dig(:rail, :starts_at))
            return render_invalid(@rail) unless attributes[:starts_at]
          end
          return render_invalid(@rail) unless @rail.update_and_recalculate(attributes)
          render json: { rail: rail_json(@rail, include_items: true) }
        end
        def destroy = (@rail.destroy!; head :no_content)

        private
        def load_parent_schedule = @schedule = current_conference.schedules.find(params[:schedule_id])
        def load_rail = @rail = @schedule.schedule_rails.find(params[:id])
        def rail_params = params.require(:rail).permit(:content)
        def parse_time(value)
          parsed = (ActiveSupport::TimeZone[current_conference.timezone] || Time.zone).parse(value.to_s)
          parsed
        rescue ArgumentError
          nil
        end
      end
    end
  end
end
