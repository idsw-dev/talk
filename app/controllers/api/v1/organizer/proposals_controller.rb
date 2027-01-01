module Api
  module V1
    module Organizer
      class ProposalsController < BaseController
        before_action :require_api_organizer!

        def index
          proposals = current_conference.proposals.includes(
            { speaker_profile: :user },
            :track,
            :session_format,
            :audience_level,
            :proposal_tags,
            :proposal_links,
            :co_speakers,
            { proposal_answers: :custom_question }
          ).order(updated_at: :desc)

          proposals = proposals.where(status: params[:status]) if params[:status].present?
          ratings_by_proposal_id = current_conference.reviewer_assignments
            .where(reviewer: current_user, proposal_id: proposals.select(:id))
            .includes(review: :review_scores)
            .index_by(&:proposal_id)

          render json: {
            rubric: RubricSerializer.new(current_conference.active_rubric),
            proposals: proposals.map do |proposal|
              OrganizerProposalSerializer.new(proposal, rating: ratings_by_proposal_id[proposal.id]&.review)
            end
          }
        end
      end
    end
  end
end
