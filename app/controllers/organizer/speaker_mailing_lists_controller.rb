module Organizer
  class SpeakerMailingListsController < BaseController
    include TalkDecisionFilters

    before_action :set_list, except: %i[index create]
    before_action :set_decision_filters, only: %i[show add_speakers]
    rescue_from ActiveRecord::RecordInvalid, with: :invalid_record

    def index
      @lists = current_conference.speaker_mailing_lists.order(:name, :id)
      @list = current_conference.speaker_mailing_lists.new
    end

    def create
      list = current_conference.speaker_mailing_lists.create!(params.require(:speaker_mailing_list).permit(:name))
      redirect_to organizer_speaker_mailing_list_path(list), notice: "Recipient list created."
    end

    def show
    end

    def update
      @list.with_lock { @list.update!(params.require(:speaker_mailing_list).permit(:name, :subject, :body)) }
      redirect_to organizer_speaker_mailing_list_path(@list), notice: "List and message saved."
    end

    def add_recipient
      @list.with_lock { @list.recipients.create!(params.require(:recipient).permit(:name, :email)) }
      redirect_to organizer_speaker_mailing_list_path(@list), notice: "Recipient added."
    end

    def remove_recipient
      @list.with_lock { @list.recipients.find(params[:recipient_id]).destroy! }
      redirect_to organizer_speaker_mailing_list_path(@list), notice: "Recipient removed."
    end

    def add_speakers
      confirmation = params[:confirmation_state].to_s
      raise ActionController::BadRequest, "Invalid confirmation state" unless confirmation.in?([ "", "confirmed", "unconfirmed" ])

      talks = filtered_talks
      confirmed_ids = TalkInvitation.where(invalidated_at: nil).where.not(confirmed_at: nil).select(:proposal_id)
      talks = talks.where(id: confirmed_ids) if confirmation == "confirmed"
      talks = talks.where.not(id: confirmed_ids) if confirmation == "unconfirmed"
      @list.with_lock do
        talks.includes(speaker_profile: :user).each do |talk|
          profile = talk.speaker_profile
          @list.recipients.find_or_create_by!(email: profile.user.email) { |recipient| recipient.name = profile.name }
        end
      end
      redirect_to organizer_speaker_mailing_list_path(@list), notice: "Matching speakers added. Each email address appears once."
    end

    def preview
      unless ready_to_send?
        return redirect_to organizer_speaker_mailing_list_path(@list), alert: "Save a subject, body, and at least one recipient first."
      end
      @snapshot = @list.snapshot
      @confirmation = verifier.generate({ "snapshot" => @snapshot, "organizer_id" => current_user.id, "nonce" => SecureRandom.hex(24) }, expires_in: 20.minutes, purpose: "speaker-mailing")
    end

    def send_email
      reviewed = verifier.verified(params[:confirmation].to_s, purpose: "speaker-mailing")
      @list.with_lock do
        unless ready_to_send? && reviewed && reviewed["organizer_id"] == current_user.id && reviewed["snapshot"] == @list.snapshot
          return redirect_to organizer_speaker_mailing_list_path(@list), alert: "The message or recipients changed, or the review expired. Review the email again."
        end
        mailing = @list.speaker_mailings.create!(confirmation_digest: Digest::SHA256.hexdigest(params[:confirmation]))
        helpers = ApplicationController.helpers
        html = helpers.tag.div(helpers.render_markdown(@list.body), style: "max-width: 640px; margin: auto; padding: 24px; font-family: Arial, sans-serif; font-size: 16px; line-height: 1.6; color: #172033; background: #ffffff;").to_s
        @list.recipients.order(:email).each do |recipient|
          mailing.email_deliveries.create!(conference: current_conference, template_key: "speaker_communication",
            recipient_email: recipient.email, subject: @list.subject, body_snapshot: @list.body,
            delivery_mode: ENV.fetch("EMAIL_DELIVERY_MODE", Rails.env.production? ? "real" : "simulate"),
            provider: ENV.fetch("EMAIL_PROVIDER", "resend"), status: "pending",
            variables_json: {}, metadata_json: { "html_body" => html, "reply_to" => current_conference.inbound_email_address })
        end
        AuditLog.record(action: "speaker_mailing.queued", actor: current_user, target: mailing, conference: current_conference, request: request, metadata: { recipient_count: @list.recipients.count })
      end
      redirect_to organizer_speaker_mailing_list_path(@list), notice: "Emails queued. Check Email Deliveries for results."
    rescue ActiveRecord::RecordNotUnique
      redirect_to organizer_speaker_mailing_list_path(@list), alert: "This reviewed email was already queued."
    end

    private

    def ready_to_send?
      @list.subject.present? && @list.body.present? && @list.recipients.exists?
    end

    def verifier
      Rails.application.message_verifier("speaker-mailing")
    end

    def set_list
      @list = current_conference.speaker_mailing_lists.find(params[:id])
    end

    def invalid_record(error)
      redirect_to(@list&.persisted? ? organizer_speaker_mailing_list_path(@list) : organizer_speaker_mailing_lists_path, alert: error.record.errors.full_messages.to_sentence)
    end
  end
end
