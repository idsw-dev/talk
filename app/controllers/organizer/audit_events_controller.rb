module Organizer
  class AuditEventsController < BaseController
    def index
      @audit_events = AuditEvent.where(conference_id: current_conference.id).recent
      @audit_events = @audit_events.where(action: params[:action_name]) if params[:action_name].present?
      @audit_events = @audit_events.where(actor_type: params[:actor_type]) if params[:actor_type].present?
      @audit_events = @audit_events.where(target_type: params[:target_type]) if params[:target_type].present?
      @audit_events = @audit_events.where("created_at >= ?", Time.zone.parse(params[:from])) if params[:from].present?
      @audit_events = @audit_events.where("created_at <= ?", Time.zone.parse(params[:to])) if params[:to].present?
      @audit_events = @audit_events.limit(100)
    rescue ArgumentError
      redirect_to organizer_audit_events_path, alert: "Use valid dates for audit filters."
    end
  end
end
