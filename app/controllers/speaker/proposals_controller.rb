module Speaker
  class ProposalsController < ApplicationController
    before_action :require_user!
    before_action :set_collections, only: %i[edit update preview submit]
    before_action :set_proposal, only: %i[edit update preview submit retract destroy]

    def new
      if current_conference.cfp_closed?
        redirect_to speaker_dashboard_path, alert: deadline_passed_message
        return
      end

      profile = current_user.ensure_speaker_profile!
      proposal = current_conference.proposals.create!(speaker_profile: profile, last_saved_at: Time.current)
      AuditLog.record(action: "proposal.created", actor: current_user, target: proposal, conference: current_conference, request: request)
      redirect_to edit_speaker_proposal_path(proposal)
    end

    def edit
      unless @proposal.editable_by_speaker?
        redirect_to preview_speaker_proposal_path(@proposal), alert: @proposal.author_edit_lock_message
        return
      end

      build_form_rows
    end

    def update
      @proposal.with_lock do
        if current_conference.cfp_closed?
          redirect_to edit_speaker_proposal_path(@proposal), alert: deadline_passed_message
          return
        end

        unless @proposal.editable_by_speaker?
          redirect_to preview_speaker_proposal_path(@proposal), alert: @proposal.author_edit_lock_message
          return
        end

        before = @proposal.attributes
        assign_tag_ids

        if save_proposal_and_answers
          AuditLog.record(action: "proposal.updated", actor: current_user, target: @proposal, conference: current_conference, request: request, before_snapshot: before, after_snapshot: @proposal)
          redirect_to edit_speaker_proposal_path(@proposal), notice: "Draft saved."
        else
          build_form_rows
          render :edit, status: :unprocessable_entity
        end
      end
    end

    def preview
    end

    def submit
      @proposal.with_lock do
        if current_conference.cfp_closed?
          redirect_to preview_speaker_proposal_path(@proposal), alert: deadline_passed_message
          return
        end

        unless @proposal.editable_by_speaker?
          redirect_to preview_speaker_proposal_path(@proposal), alert: @proposal.author_edit_lock_message
          return
        end

        @proposal.status = "submitted"
        @proposal.submitted_at ||= Time.current

        if @proposal.save
          AuditLog.record(action: "proposal.submitted", actor: current_user, target: @proposal, conference: current_conference, request: request, after_snapshot: @proposal)
          send_confirmation_emails
          OrganizerSubmissionNotification.enqueue!(proposal: @proposal, event: :submitted)
          redirect_to speaker_dashboard_path, notice: "Proposal submitted. Retract to Edit before making changes; editing locks once a reviewer begins."
        elsif @proposal.speaker_profile.missing_submission_fields.any?
          redirect_to edit_speaker_profile_path(return_to: preview_speaker_proposal_path(@proposal)), alert: "Complete your speaker profile before final submission."
        else
          render :preview, status: :unprocessable_entity
        end
      end
    end

    def retract
      @proposal.with_lock do
        unless @proposal.retractable_to_edit?
          redirect_to preview_speaker_proposal_path(@proposal), alert: @proposal.author_edit_lock_message
          return
        end

        before = @proposal.attributes
        @proposal.retract_to_edit!
        AuditLog.record(action: "proposal.retracted_to_edit", actor: current_user, target: @proposal, conference: current_conference, request: request, before_snapshot: before, after_snapshot: @proposal)
        OrganizerSubmissionNotification.enqueue!(proposal: @proposal, event: :retracted)
      end
      redirect_to edit_speaker_proposal_path(@proposal), notice: "Submission cancelled. Your proposal is now a draft."
    end

    def destroy
      unless @proposal.deletable_by_speaker?
        redirect_to speaker_dashboard_path, alert: "Only a draft proposal can be deleted."
        return
      end

      before = @proposal.attributes
      @proposal.destroy!
      AuditLog.record(action: "proposal.deleted", actor: current_user, target: @proposal, conference: current_conference, request: request, before_snapshot: before)
      redirect_to speaker_dashboard_path, notice: "Proposal deleted."
    end

    private

    def set_proposal
      @proposal = current_user.ensure_speaker_profile!.proposals.find(params[:id])
    end

    def set_collections
      @tracks = current_conference.tracks.active
      @formats = current_conference.session_formats.active
      @levels = current_conference.audience_levels.active
      @tags = current_conference.proposal_tags.active
      @questions = current_conference.custom_questions.active.includes(:custom_question_options)
      @cfp_setting = current_conference.cfp_setting
    end

    def proposal_params
      params.require(:proposal).permit(
        :title, :abstract, :excerpt_summary, :session_format_id, :track_id, :audience_level_id, :audience, :key_takeaways,
        proposal_links_attributes: %i[id url label position _destroy],
        co_speakers_attributes: %i[id name email bio affiliation position _destroy]
      )
    end

    def build_form_rows
      @proposal.proposal_links.load
      @proposal.co_speakers.load
    end

    def assign_tag_ids
      @proposal.proposal_tag_ids = Array(params.dig(:proposal, :proposal_tag_ids)).reject(&:blank?)
    end

    def save_proposal_and_answers
      @proposal.assign_attributes(proposal_params)
      @proposal.last_saved_at = Time.current
      assign_answers

      proposal_valid = @proposal.valid?
      answers_valid = validate_answers
      return false unless proposal_valid && answers_valid

      ActiveRecord::Base.transaction do
        @proposal.save!
        @assigned_answers.each(&:save!)
      end

      true
    end

    def assign_answers
      @assigned_answers = []

      params.fetch(:answers, {}).each do |question_id, value|
        question = @questions.detect { |candidate| candidate.id == question_id.to_i }
        next unless question

        answer = @proposal.proposal_answers.find_or_initialize_by(custom_question: question)
        if question.question_type == "multi_select"
          answer.answer_json = { "values" => Array(value).reject(&:blank?) }
          answer.answer_text = nil
        else
          answer.answer_text = value == "0" ? "" : value
          answer.answer_json = {}
        end
        @assigned_answers << answer
      end
    end

    def validate_answers
      @answer_errors = {}
      @assigned_answers.all?(&:valid?).tap do
        @assigned_answers.each do |answer|
          next if answer.errors.empty?

          @answer_errors[answer.custom_question_id] = answer.errors.full_messages
          answer.errors.full_messages.each do |message|
            @proposal.errors.add(:base, "#{answer.custom_question.label}: #{message}")
          end
        end
      end
    end

    def send_confirmation_emails
      EmailDeliveryService.enqueue!(
        conference: current_conference,
        template_key: "submission_confirmation",
        recipient_email: current_user.email,
        variables: { proposal_title: @proposal.title, speaker_name: @proposal.speaker_profile.name },
        deliverable: @proposal
      )

      @proposal.co_speakers.where.not(email: [ nil, "" ]).find_each do |co_speaker|
        EmailDeliveryService.enqueue!(
          conference: current_conference,
          template_key: "co_speaker_submission_confirmation",
          recipient_email: co_speaker.email,
          variables: { proposal_title: @proposal.title, speaker_name: co_speaker.name },
          deliverable: co_speaker
        )
      end
    end

    def deadline_passed_message
      "The submission deadline has passed. Draft proposals can no longer be changed or submitted."
    end
  end
end
