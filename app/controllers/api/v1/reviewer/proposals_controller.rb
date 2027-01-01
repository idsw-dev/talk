module Api
  module V1
    module Reviewer
      class ProposalsController < BaseController
        before_action :require_api_reviewer!

        def index
          rubric = current_conference.active_rubric
          assignments = if rubric
            ReviewerAssignment.open_pool_for(conference: current_conference, reviewer: current_user).preload(
              :review,
              proposal: [ :track, :session_format, :audience_level, :proposal_tags, :proposal_links, { proposal_answers: :custom_question } ],
              review: :review_scores
            )
          else
            []
          end
          serialized = assignments.map { |assignment| serialize(assignment) }

          render json: {
            rubric: RubricSerializer.new(rubric),
            proposals: {
              unreviewed: serialized.select { |proposal| proposal[:assignment_status] != "submitted" },
              reviewed: serialized.select { |proposal| proposal[:assignment_status] == "submitted" }
            }
          }
        end

        private

        def serialize(assignment)
          ReviewerProposalSerializer.new(
            assignment,
            blind_review_enabled: current_conference.cfp_setting&.blind_review_enabled?
          ).as_json
        end
      end
    end
  end
end
