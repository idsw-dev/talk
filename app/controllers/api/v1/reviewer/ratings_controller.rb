module Api
  module V1
    module Reviewer
      class RatingsController < Api::V1::RatingsController
        before_action :require_api_reviewer!

        private

        def rating_assignment
          current_conference.reviewer_assignments.where(reviewer: current_user).find_by!(proposal_id: params[:proposal_id])
        end
      end
    end
  end
end
