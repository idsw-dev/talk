module Organizer
  class IncomingEmailsController < BaseController
    before_action :load_inbox, only: %i[index show]
    after_action do
      response.headers["Cache-Control"] = "no-store"
      response.headers["Referrer-Policy"] = "same-origin"
    end

    def index
    end

    def show
      @selected_email = current_conference.incoming_emails.find(params[:id])
      messages = @selected_email.conversation_messages.with_attached_attachments
      replies = InboxReply.where(incoming_email_id: messages.select(:id)).includes(:user, :email_deliveries)
      @conversation_truncated = messages.count + replies.count > 50
      @conversation = (messages.order(received_at: :desc, id: :desc).limit(50).to_a + replies.order(created_at: :desc, id: :desc).limit(50).to_a)
        .sort_by { |item| item.is_a?(IncomingEmail) ? item.received_at : item.created_at }.reverse.first(50)
      @conversation << @selected_email unless @conversation.any? { |item| item.is_a?(IncomingEmail) && item.id == @selected_email.id }
      render :index
    end

    def read
      email = current_conference.incoming_emails.find(params[:id])
      email.incoming_email_reads.find_or_create_by!(user: current_user)
      redirect_to organizer_incoming_email_path(email), notice: "Email marked as read."
    end

    def unread
      email = current_conference.incoming_emails.find(params[:id])
      email.incoming_email_reads.where(user: current_user).destroy_all
      redirect_to organizer_incoming_email_path(email), notice: "Email marked as unread."
    end

    def retry_import
      email = current_conference.incoming_emails.find(params[:id])
      ImportIncomingEmailJob.perform_later(email.id) unless email.status == "imported"
      redirect_to organizer_incoming_email_path(email), notice: "Email import queued."
    end

    def download
      email = current_conference.incoming_emails.find(params[:id])
      attachment = email.attachments.find(params[:attachment_id])
      send_data attachment.download, filename: attachment.filename.to_s, type: "application/octet-stream", disposition: "attachment"
    end

    private

    def load_inbox
      @page = params.fetch(:page, "1").to_s
      raise ActionController::BadRequest, "Invalid page" unless @page.match?(/\A[1-9]\d{0,4}\z/)
      @page = @page.to_i
      @query = params[:q].to_s.truncate(200)
      @unread_only = params[:unread] == "1"
      emails = current_conference.incoming_emails
      emails = emails.unread_by(current_user) if @unread_only
      if @query.present?
        match = "%#{IncomingEmail.sanitize_sql_like(@query)}%"
        emails = emails.where("subject LIKE :match ESCAPE '\\' OR from_address LIKE :match ESCAPE '\\'", match: match)
      end
      @total = emails.count
      @emails = emails.order(received_at: :desc, id: :desc).limit(50).offset((@page - 1) * 50)
      @read_ids = IncomingEmailRead.where(user: current_user, incoming_email_id: @emails.select(:id)).pluck(:incoming_email_id)
    end
  end
end
