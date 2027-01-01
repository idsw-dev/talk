module Organizer
  class SubmissionsController < BaseController
    def index
      @proposals = current_conference.proposals.includes(:speaker_profile, :track, :session_format).order(updated_at: :desc)
      @proposals = @proposals.where(status: params[:status]) if params[:status].present?
      @proposals = @proposals.where(track_id: params[:track_id]) if params[:track_id].present?
      @proposals = @proposals.where(session_format_id: params[:session_format_id]) if params[:session_format_id].present?
      @tracks = current_conference.tracks.active
      @formats = current_conference.session_formats.active
    end
  end
end
