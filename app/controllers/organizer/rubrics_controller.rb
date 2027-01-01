module Organizer
  class RubricsController < BaseController
    def edit
      @rubric = current_conference.active_rubric
      @criteria_text = @rubric&.rubric_criteria&.map { |criterion| [ criterion.name, criterion.description ].compact.join("|") }&.join("\n")
      @levels_text = @rubric&.rubric_levels&.sort_by(&:score)&.reverse&.map { |level| [ level.label, level.score, level.description ].compact.join("|") }&.join("\n")
    end

    def update
      rubric = nil
      ActiveRecord::Base.transaction do
        current_conference.rubrics.active.update_all(active: false)
        rubric = current_conference.rubrics.build(
          name: params[:name],
          committee_comments_enabled: params[:committee_comments_enabled] == "1",
          active: true
        )
        build_criteria(rubric)
        build_levels(rubric)
        rubric.save!
      end
      AuditLog.record(action: "rubric.version_created", actor: current_user, target: rubric, conference: current_conference, request: request)
      redirect_to edit_organizer_rubric_path, notice: "Rubric version activated. Existing assignments keep their original rubric."
    rescue ActiveRecord::RecordInvalid, ArgumentError => error
      @rubric = current_conference.active_rubric
      @criteria_text = params[:criteria_text]
      @levels_text = params[:levels_text]
      flash.now[:alert] = error.respond_to?(:record) ? error.record.errors.full_messages.to_sentence : error.message
      render :edit, status: :unprocessable_entity
    end

    private

    def build_criteria(rubric)
      params[:criteria_text].to_s.lines.map(&:strip).reject(&:blank?).each_with_index do |line, position|
        name, description = line.split("|", 2).map(&:strip)
        rubric.rubric_criteria.build(name: name, description: description, position: position)
      end
    end

    def build_levels(rubric)
      params[:levels_text].to_s.lines.map(&:strip).reject(&:blank?).each_with_index do |line, position|
        label, score, description = line.split("|", 3).map(&:strip)
        rubric.rubric_levels.build(label: label, score: Integer(score, 10), description: description, position: position)
      end
    end
  end
end
