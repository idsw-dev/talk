module Speaker
  class ProfilesController < ApplicationController
    before_action :require_user!
    before_action :set_profile

    def edit
      @return_to = safe_return_to
    end

    def update
      before = @profile.attributes
      @return_to = safe_return_to

      if @profile.update(profile_params)
        AuditLog.record(action: "speaker_profile.updated", actor: current_user, target: @profile, conference: current_conference, request: request, before_snapshot: before, after_snapshot: @profile)
        redirect_to(@return_to || speaker_dashboard_path, notice: "Profile saved.")
      else
        render :edit, status: :unprocessable_entity
      end
    end

    private

    def set_profile
      @profile = current_user.ensure_speaker_profile!
    end

    def profile_params
      params.require(:speaker_profile).permit(:name, :bio, :job_title, :affiliation, :location, :timezone, :website_url, :social_url, :organizer_notes)
    end

    def safe_return_to
      path = params[:return_to].to_s
      path.start_with?("/") && !path.start_with?("//") ? path : nil
    end
  end
end
