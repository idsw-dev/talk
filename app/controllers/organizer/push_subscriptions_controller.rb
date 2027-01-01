module Organizer
  class PushSubscriptionsController < BaseController
    after_action -> { response.headers["Cache-Control"] = "no-store" }

    def index
      subscriptions = current_conference.organizer_push_subscriptions.where(user: current_user, user_session: @current_user_session, vapid_public_key: OrganizerWebPush.public_key)
      render json: { subscriptions: subscriptions.map { |item| { id: item.id, endpoint: item.endpoint } } }
    end

    def create
      return render json: { error: "VAPID keys are not configured" }, status: :service_unavailable unless OrganizerWebPush.configured?
      return render json: { error: "The notification key changed. Reload this page." }, status: :conflict unless params.dig(:subscription, :vapid_public_key) == OrganizerWebPush.public_key
      attributes = params.require(:subscription).permit(:endpoint, :p256dh, :auth_key)
      subscription = current_conference.organizer_push_subscriptions.where(user: current_user).find_or_initialize_by(endpoint_digest: Digest::SHA256.hexdigest(attributes[:endpoint].to_s))
      subscription.assign_attributes(attributes.merge(user_session: @current_user_session, vapid_public_key: OrganizerWebPush.public_key,
        device_name: request.user_agent.to_s.truncate(120)))
      subscription.save!
      render json: { id: subscription.id }, status: :created
    rescue ActiveRecord::RecordInvalid => error
      render json: { error: error.record.errors.full_messages.to_sentence }, status: :unprocessable_entity
    end

    def destroy
      current_conference.organizer_push_subscriptions.where(user: current_user).find(params[:id]).destroy!
      head :no_content
    end
  end
end
