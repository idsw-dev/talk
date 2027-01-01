module Organizer
  class InboxSettingsController < BaseController
    def edit
    end

    def update
      address = params.require(:conference).permit(:inbound_email_address)
      current_conference.update!(address)
      AuditLog.record(action: "inbox.settings_updated", actor: current_user, target: current_conference, conference: current_conference, request: request)
      redirect_to edit_organizer_inbox_settings_path, notice: "Receiving address saved. Use Import existing email to load earlier messages."
    rescue ActiveRecord::RecordInvalid => error
      flash.now[:alert] = error.record.errors.full_messages.to_sentence
      render :edit, status: :unprocessable_entity
    end
  end
end
