module Speaker
  class DashboardController < ApplicationController
    before_action :require_user!

    def show
      @speaker_profile = current_user.ensure_speaker_profile!
      @proposals = @speaker_profile.proposals.includes(:track, :session_format, talk_invitations: [ :speaker_response, :email_delivery ]).order(updated_at: :desc)
    end
  end
end
