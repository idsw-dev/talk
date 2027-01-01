module Organizer
  class SetupController < BaseController
    class UnsafeOptionRemoval < StandardError; end

    def edit
      load_setup
    end

    def update
      before = current_conference.attributes.merge("cfp_setting" => current_conference.cfp_setting&.attributes)
      ActiveRecord::Base.transaction do
        current_conference.update!(conference_params)
        cfp_setting.update!(cfp_params)
        sync_options(Track, params[:tracks_text])
        sync_options(SessionFormat, params[:formats_text], default_duration: true)
        sync_options(AudienceLevel, params[:levels_text])
        sync_options(ProposalTag, params[:tags_text])
        sync_existing_questions
        create_question if params[:custom_question].present? && params[:custom_question][:label].present?
      end

      AuditLog.record(action: "cfp_settings.updated", actor: current_user, target: cfp_setting, conference: current_conference, request: request, before_snapshot: before, after_snapshot: current_conference.attributes.merge("cfp_setting" => cfp_setting.attributes))
      redirect_to edit_organizer_setup_path, notice: "Setup saved."
    rescue ActiveRecord::RecordInvalid => error
      load_setup
      flash.now[:alert] = error.record.errors.full_messages.to_sentence
      render :edit, status: :unprocessable_entity
    rescue UnsafeOptionRemoval => error
      load_setup
      flash.now[:alert] = error.message
      render :edit, status: :unprocessable_entity
    end

    def publish
      blockers = current_conference.publish_blockers
      if blockers.any?
        redirect_to edit_organizer_setup_path, alert: "Cannot publish yet: #{blockers.to_sentence}."
        return
      end

      cfp_setting.update!(published_at: Time.current)
      AuditLog.record(action: "cfp.published", actor: current_user, target: cfp_setting, conference: current_conference, request: request)
      redirect_to edit_organizer_setup_path, notice: "CFP published."
    end

    def unpublish
      cfp_setting.update!(published_at: nil)
      AuditLog.record(action: "cfp.unpublished", actor: current_user, target: cfp_setting, conference: current_conference, request: request)
      redirect_to edit_organizer_setup_path, notice: "CFP unpublished."
    end

    private

    def load_setup
      @conference = current_conference
      @cfp_setting = cfp_setting
      @tracks_text = current_conference.tracks.active.map(&:name).join("\n")
      @formats_text = current_conference.session_formats.active.map { |format| [ format.name, format.default_duration_minutes ].compact.join("|") }.join("\n")
      @levels_text = current_conference.audience_levels.active.map(&:name).join("\n")
      @tags_text = current_conference.proposal_tags.active.map(&:name).join("\n")
      @custom_questions = current_conference.custom_questions.active.includes(:custom_question_options, :proposal_answers)
      @setup_checklist = current_conference.setup_checklist
    end

    def cfp_setting
      @cfp_setting ||= current_conference.cfp_setting || current_conference.create_cfp_setting!
    end

    def conference_params
      params.require(:conference).permit(:name, :slug, :description, :starts_on, :ends_on, :location_name, :timezone, :contact_email, :submission_notification_email)
    end

    def cfp_params
      params.require(:cfp_setting).permit(:opens_at, :closes_at, :edit_deadline_at, :public_title, :public_intro, :eligibility_notes, :review_process_notes, :blind_review_enabled)
    end

    def sync_options(model, text, default_duration: false)
      lines = text.to_s.lines.map(&:strip).reject(&:blank?)
      names = lines.map { |line| line.split("|", 2).first.strip }
      prevent_used_option_removal!(model, names)
      current_conference.public_send(model.model_name.collection).update_all(active: false)

      lines.each_with_index do |line, index|
        name, duration = line.split("|", 2).map(&:strip)
        record = current_conference.public_send(model.model_name.collection).find_or_initialize_by(name: name)
        record.position = index
        record.active = true
        record.default_duration_minutes = duration.presence if default_duration && record.respond_to?(:default_duration_minutes=)
        record.save!
      end
    end

    def prevent_used_option_removal!(model, names)
      relation = current_conference.public_send(model.model_name.collection).active.where.not(name: names)
      used = relation.where(id: used_option_ids(model)).pluck(:name)
      return if used.empty?

      raise UnsafeOptionRemoval, "Cannot remove #{model.model_name.human.downcase} already used by proposals: #{used.to_sentence}."
    end

    def used_option_ids(model)
      case model.name
      when "Track"
        current_conference.proposals.where.not(track_id: nil).select(:track_id)
      when "SessionFormat"
        current_conference.proposals.where.not(session_format_id: nil).select(:session_format_id)
      when "AudienceLevel"
        current_conference.proposals.where.not(audience_level_id: nil).select(:audience_level_id)
      when "ProposalTag"
        ProposalTagging.joins(:proposal).where(proposals: { conference_id: current_conference.id }).select(:proposal_tag_id)
      else
        model.none
      end
    end

    def create_question
      question = nil
      ActiveRecord::Base.transaction do
        question = current_conference.custom_questions.build(
          label: params[:custom_question][:label],
          help_text: params[:custom_question][:help_text],
          question_type: params[:custom_question][:question_type],
          required: params[:custom_question][:required] == "1",
          visibility: params[:custom_question][:visibility],
          position: current_conference.custom_questions.maximum(:position).to_i + 1
        )
        question.save!(validate: false)

        params[:custom_question][:options_text].to_s.lines.map(&:strip).reject(&:blank?).each_with_index do |label, index|
          question.custom_question_options.create!(label: label, position: index)
        end
        question.save!
      end

      AuditLog.record(action: "custom_question.created", actor: current_user, target: question, conference: current_conference, request: request, after_snapshot: question)
    end

    def sync_existing_questions
      params.fetch(:custom_questions, {}).each do |id, attributes|
        question = current_conference.custom_questions.find(id)
        sync_existing_question(question, attributes.to_unsafe_h)
      end
    end

    def sync_existing_question(question, attributes)
      before = question.attributes

      if attributes["deactivate"] == "1"
        question.update!(active: false)
        AuditLog.record(action: "custom_question.deactivated", actor: current_user, target: question, conference: current_conference, request: request, before_snapshot: before, after_snapshot: question)
        return
      end

      question.assign_attributes(
        label: attributes["label"],
        help_text: attributes["help_text"],
        required: attributes["required"] == "1",
        visibility: attributes["visibility"],
        position: attributes["position"].to_i
      )

      if question.editable_type_and_options?
        question.question_type = attributes["question_type"] if attributes["question_type"].present?
        question.save!(validate: false)
        sync_question_options(question, attributes["options_text"])
        question.reload.save!
      else
        question.save!
      end

      AuditLog.record(action: "custom_question.updated", actor: current_user, target: question, conference: current_conference, request: request, before_snapshot: before, after_snapshot: question)
    end

    def sync_question_options(question, options_text)
      labels = options_text.to_s.lines.map(&:strip).reject(&:blank?)
      question.custom_question_options.update_all(active: false)

      labels.each_with_index do |label, index|
        option = question.custom_question_options.find_or_initialize_by(value: label.parameterize)
        option.label = label
        option.position = index
        option.active = true
        option.save!
      end
    end
  end
end
