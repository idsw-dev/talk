module Api
  module V1
    module Organizer
      class SubmittersController < BaseController
        before_action :require_api_organizer!

        def index
          profiles = SpeakerProfile.includes(:user, proposals: [ :track, :session_format ])
            .joins(:proposals)
            .where(proposals: { conference_id: current_conference.id, status: "submitted" })
            .distinct
            .order(:name)

          render json: {
            submitters: profiles.map { |profile| OrganizerSubmitterSerializer.new(profile, conference: current_conference) }
          }
        end
      end
    end
  end
end
