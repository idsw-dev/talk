module TalkDecisionFilters
  extend ActiveSupport::Concern

  private

  def set_decision_filters
    @session_formats = current_conference.session_formats.active
    @filter_params = {}
    format = params[:session_format_id]
    decision = params[:organizer_decision]
    unless format.nil? || (format.is_a?(String) && (format.blank? || format.match?(/\A[1-9]\d*\z/) && @session_formats.exists?(id: format)))
      raise ActionController::BadRequest, "Invalid talk type"
    end
    unless decision.nil? || (decision.is_a?(String) && (decision.blank? || decision.in?(Proposal::DECISIONS)))
      raise ActionController::BadRequest, "Invalid organizer decision"
    end
    @filter_params[:session_format_id] = format if format.present?
    @filter_params[:organizer_decision] = decision if decision.present?
  end

  def filtered_talks
    scope = current_conference.proposals.submitted
    scope = scope.where(session_format_id: @filter_params[:session_format_id]) if @filter_params[:session_format_id]
    scope = scope.where(decision: @filter_params[:organizer_decision]) if @filter_params[:organizer_decision]
    scope
  end

  def decisions_path
    organizer_talk_decisions_path(@filter_params)
  end
end
