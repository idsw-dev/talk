module Api
  module V1
    module Organizer
      class RatingsController < Api::V1::RatingsController
        class ActiveRubricMissing < StandardError; end
        class ProposalNotSubmitted < StandardError; end

        before_action :require_api_organizer!
        rescue_from ActiveRubricMissing, with: :render_active_rubric_missing
        rescue_from ProposalNotSubmitted, with: :render_proposal_not_submitted

        private

        def rating_assignment
          proposal = current_conference.proposals.find(params[:proposal_id])
          raise ProposalNotSubmitted unless proposal.submitted?

          rubric = current_conference.active_rubric
          raise ActiveRubricMissing unless rubric

          assignment = current_conference.reviewer_assignments.find_or_create_by!(proposal: proposal, reviewer: current_user) do |new_assignment|
            new_assignment.rubric = rubric
          end
          audit_assignment_creation(assignment) if assignment.previously_new_record?
          assignment
        end

        def audit_assignment_creation(assignment)
          AuditLog.record(
            action: "review_assignment.created",
            actor: current_user,
            target: assignment,
            conference: current_conference,
            request: request,
            metadata: { proposal_id: assignment.proposal_id, rubric_id: assignment.rubric_id }
          )
        end

        def allow_submitted_edit?
          true
        end

        def reopen_allowed?
          false
        end

        def render_active_rubric_missing
          render_error(:conflict, "active_rubric_missing", "An active rubric is required before proposals can be rated.")
        end

        def render_proposal_not_submitted
          render_error(:unprocessable_entity, "proposal_not_submitted", "Only submitted proposals can be rated.")
        end
      end
    end
  end
end
