module Api
  module V1
    module Organizer
      class ScheduleItemsController < SchedulesController
        before_action :load_schedule
        before_action :load_rail
        before_action :load_item, only: %i[show update destroy move]

        def index = render json: { items: @rail.schedule_slots.map { |slot| item_json(slot) } }
        def show = render json: { item: item_json(@item) }
        def create
          item = @rail.add_slot(item_params)
          return render_invalid_item(item) unless item.persisted?
          render json: { item: item_json(item) }, status: :created
        end
        def update
          item = @rail.update_slot(@item, item_params)
          return render_invalid_item(item) if item.errors.any?
          render json: { item: item_json(item) }
        end
        def destroy
          @rail.destroy_slot!(@item)
          head :no_content
        end
        def move
          offset = params[:offset]
          return render_error(:unprocessable_entity, "invalid_move", "Offset must be -1 or 1.") unless offset.is_a?(Integer) && [ -1, 1 ].include?(offset)
          return render_error(:unprocessable_entity, "invalid_move", "The item cannot move further.") unless @rail.move_slot!(@item, offset)
          render json: { items: @rail.schedule_slots.map { |slot| item_json(slot) } }
        end

        private
        def load_schedule = @schedule = current_conference.schedules.find(params[:schedule_id])
        def load_rail = @rail = @schedule.schedule_rails.find(params[:schedule_rail_id])
        def load_item = @item = @rail.schedule_slots.find(params[:id])
        def item_params
          attributes = params.require(:item).permit(:content, :duration_minutes, :buffer_before_minutes, :buffer_after_minutes, :proposal_id)
          attributes[:proposal] = current_conference.proposals.find(attributes.delete(:proposal_id)) if attributes[:proposal_id].present?
          attributes
        end
        def render_invalid_item(item)
          render_error(:unprocessable_entity, "invalid_schedule_item", "The schedule item is invalid.", details: item.errors.to_hash(true))
        end
      end
    end
  end
end
