module Organizer
  class TalkDecisionsController < BaseController
    include TalkDecisionFilters

    before_action :set_decision_filters
    before_action :load_proposals, only: :index

    def index
      TalkDecisionDeliveryService.ensure_templates!(current_conference)
      @generic_template = current_conference.email_templates.find_by!(template_key: "talk_generic")
      @accepted_template = current_conference.email_templates.find_by!(template_key: "talk_accepted")
      @rejected_template = current_conference.email_templates.find_by!(template_key: "talk_rejected")
    end

    def decide
      proposal = current_conference.proposals.find(params[:id])
      proposal.decide!(decision_param)
      AuditLog.record(action: "proposal.#{proposal.decision}", actor: current_user, target: proposal, conference: current_conference, request: request)
      redirect_back fallback_location: decisions_path, notice: "Decision saved for #{proposal.title}."
    rescue TalkAuthorDispatchGate::Busy => error
      redirect_back fallback_location: decisions_path, alert: error.message
    end

    def bulk_decide
      proposals = selected_proposals.to_a
      saved = []
      busy = []
      proposals.each do |proposal|
        begin
          proposal.decide!(decision_param)
          saved << proposal.id
          AuditLog.record(action: "proposal.#{proposal.decision}", actor: current_user, target: proposal, conference: current_conference, request: request, metadata: { bulk: true })
        rescue TalkAuthorDispatchGate::Busy
          busy << proposal.title
        end
      end
      AuditLog.record(action: "proposal.bulk_decision", actor: current_user, conference: current_conference, request: request, metadata: { decision: decision_param, proposal_ids: saved, busy: busy })
      notice = "Decision saved for #{saved.count} talks."
      notice += " #{busy.count} talks could not be saved because email dispatch or a decision save is in progress. Try again: #{busy.join(', ')}." if busy.any?
      redirect_to decisions_path, notice: notice
    end

    def send_email
      proposal = current_conference.proposals.find(params[:id])
      delivery = TalkDecisionDeliveryService.send!(proposal: proposal, decision: decision_param)
      action = delivery.skipped? ? "proposal.decision_email_skipped" : "proposal.decision_email_queued"
      AuditLog.record(action: action, actor: current_user, target: delivery, conference: current_conference, request: request)
      notice = delivery.skipped? ? "Email skipped for #{proposal.title}. 1 skipped because author has accepted submission." : "Email queued for #{proposal.title}."
      redirect_back fallback_location: decisions_path, notice: notice
    rescue TalkDecisionDeliveryService::DuplicateDelivery, TalkDecisionDeliveryService::WrongDecision => error
      redirect_back fallback_location: decisions_path, alert: error.message
    end

    def preview_email
      build_email_preview
      render :confirm_email
    end

    def bulk_send_email
      # A direct POST cannot send mail without a signed, reviewed snapshot.
      reviewed = email_confirmation_verifier.verified(params[:confirmation].to_s, purpose: "talk-decision-emails")
      proposals = selected_proposals.to_a
      with_author_gates(proposals.uniq { |proposal| proposal.speaker_profile.user_id }.sort_by { |proposal| proposal.speaker_profile.user_id }) do
        Proposal.transaction do
          build_email_preview
          if reviewed != email_confirmation_payload
            flash.now[:alert] = "The selection, decisions, or recipients changed, or the confirmation expired. Review the counts and confirm again."
            render :confirm_email, status: :unprocessable_entity
          elsif @email_preview.eligible.empty?
            render :confirm_email, status: :unprocessable_entity
          else
            queue_reviewed_emails
          end
        end
      end
    rescue TalkAuthorDispatchGate::Busy => error
      redirect_to decisions_path, alert: error.message
    end

    def test_email
      delivery = TalkDecisionDeliveryService.test!(conference: current_conference, organizer: current_user, decision: test_type_param)
      AuditLog.record(action: "proposal.decision_email_test_queued", actor: current_user, target: delivery, conference: current_conference, request: request, metadata: { decision: test_type_param })
      redirect_to decisions_path, notice: "Test email queued for #{current_user.email}. No speaker was contacted."
    end

    def update_templates
      TalkDecisionDeliveryService.ensure_templates!(current_conference)
      accepted_template = current_conference.email_templates.find_by!(template_key: "talk_accepted")
      rejected_template = current_conference.email_templates.find_by!(template_key: "talk_rejected")
      generic_template = current_conference.email_templates.find_by!(template_key: "talk_generic")
      before = { generic: generic_template.attributes, accepted: accepted_template.attributes, rejected: rejected_template.attributes }
      ActiveRecord::Base.transaction do
        generic_template.update!(template_params["talk_generic"]) if template_params["talk_generic"]
        accepted_template.assign_attributes(template_params.fetch("talk_accepted"))
        rejected_template.assign_attributes(template_params.fetch("talk_rejected"))
        accepted_template.save!
        rejected_template.save!
        AuditLog.record!(action: "proposal.decision_email_templates_updated", actor: current_user, target: accepted_template, conference: current_conference, request: request, before_snapshot: before, after_snapshot: { generic: generic_template.attributes, accepted: accepted_template.attributes, rejected: rejected_template.attributes })
      end
      redirect_to decisions_path, notice: "Decision email messages saved."
    rescue ActiveRecord::RecordInvalid => error
      redirect_to decisions_path, alert: error.record.errors.full_messages.to_sentence
    end

    private

    def build_email_preview
      @email_preview = TalkDecisionEmailPreview.new(selected_proposals.includes(speaker_profile: :user).to_a)
      @confirmation = email_confirmation_verifier.generate(email_confirmation_payload, purpose: "talk-decision-emails", expires_in: 20.minutes)
    end

    def email_confirmation_verifier
      Rails.application.message_verifier("talk-decision-emails")
    end

    def email_confirmation_payload
      { "organizer_id" => current_user.id, "conference_id" => current_conference.id,
        "filters" => @filter_params.stringify_keys, "rows" => @email_preview.rows }
    end

    def with_author_gates(proposals, &block)
      return yield if proposals.empty?

      TalkAuthorDispatchGate.synchronize(proposals.first) { with_author_gates(proposals.drop(1), &block) }
    end

    def queue_reviewed_emails
      queued = 0
      failed = []
      @email_preview.eligible.each do |row|
        proposal = @email_preview.proposals.find { |item| item.id == row.fetch("id") }
        begin
          delivery = TalkDecisionDeliveryService.send!(proposal: proposal, decision: row.fetch("decision"))
          queued += 1 unless delivery.skipped?
          AuditLog.record(action: "proposal.decision_email_queued", actor: current_user, target: delivery, conference: current_conference, request: request, metadata: { bulk: true })
        rescue StandardError => error
          failed << proposal.title
          AuditLog.record(action: "proposal.decision_email_failed", actor: current_user, target: proposal, conference: current_conference, request: request, metadata: { bulk: true, error: error.message })
        end
      end
      AuditLog.record(action: "proposal.bulk_decision_email", actor: current_user, conference: current_conference, request: request, metadata: { queued: queued, skipped: @email_preview.skipped.count, failed: failed })
      notice = "#{queued} emails queued. #{@email_preview.skipped.count} talks skipped. #{failed.count} talks failed."
      notice += " Failed: #{failed.join(', ')}." if failed.any?
      redirect_to decisions_path, notice: notice
    end

    def load_proposals
      @proposals = filtered_talks.includes(:session_format, { speaker_profile: :user }, { talk_invitations: :speaker_response })
        .order(Arel.sql("CASE WHEN proposals.decision = 'accepted' THEN 0 ELSE 1 END"), :title, :id)
    end

    def selected_proposals
      filtered_talks.where(id: Array(params[:proposal_ids]))
    end

    def decision_param
      value = params.require(:decision)
      raise ActionController::BadRequest, "Invalid decision" unless value.in?(%w[accepted rejected])
      value
    end

    def test_type_param
      value = params.require(:decision)
      raise ActionController::BadRequest, "Invalid email type" unless TalkDecisionDeliveryService::TEMPLATE_KEYS.key?(value)
      value
    end

    def template_params
      params.require(:email_templates).permit(talk_accepted: %i[subject body], talk_rejected: %i[subject body], talk_generic: %i[subject body]).to_h
    end
  end
end
