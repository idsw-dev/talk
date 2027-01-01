module Organizer
  class EmailDeliveriesController < BaseController
    def index
      @deliveries = current_conference.email_deliveries.includes(:retry_of).recent
      @deliveries = @deliveries.where(status: params[:status]) if params[:status].present?
    end

    def retry
      delivery = current_conference.email_deliveries.find(params[:id])
      retried = EmailDeliveryService.retry!(delivery)
      AuditLog.record(
        action: "email_delivery.retry_requested",
        actor: current_user,
        target: retried,
        conference: current_conference,
        request: request,
        metadata: { retry_of_id: delivery.id }
      )
      notice = retried.skipped? ? "Email retry skipped. #{retried.error_message}." : "Email retry queued."
      redirect_to organizer_email_deliveries_path(status: retried.skipped? ? "skipped" : "failed"), notice: notice
    rescue EmailDeliveryService::DeliveryError => error
      redirect_to organizer_email_deliveries_path(status: params[:status]), alert: error.message
    end
  end
end
