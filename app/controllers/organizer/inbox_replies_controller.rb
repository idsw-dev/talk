module Organizer
  class InboxRepliesController < BaseController
    before_action :set_email
    after_action do
      response.headers["Cache-Control"] = "no-store"
      response.headers["Referrer-Policy"] = "same-origin"
    end

    def preview
      @body = params.require(:reply).permit(:body).fetch(:body, "")
      @snapshot, @confirmation = InboxReplyMessage.new(@email, @body).review(current_user)
    rescue InboxReplyMessage::Error => error
      @error = error.message
      render :preview, status: :unprocessable_entity
    end

    def create
      body = params.require(:reply).permit(:body).fetch(:body, "")
      reply = InboxReplyMessage.new(@email, body).queue!(current_user, params[:confirmation])
      AuditLog.record(action: "inbox.reply_queued", actor: current_user, target: reply, conference: current_conference, request: request)
      redirect_to organizer_incoming_email_path(@email), notice: "Reply queued. Delivery status is shown in the conversation."
    rescue InboxReplyMessage::Error => error
      @body = body
      @error = error.message
      render :preview, status: :unprocessable_entity
    end

    private

    def set_email
      @email = current_conference.incoming_emails.find(params[:incoming_email_id])
    end
  end
end
