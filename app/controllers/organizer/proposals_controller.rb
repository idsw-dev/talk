module Organizer
  class ProposalsController < BaseController
    include TalkDecisionFilters

    before_action :set_decision_filters, if: -> { params[:from] == "talk_decisions" }

    def show
      @proposal = current_conference.proposals.includes(
        :speaker_profile,
        :proposal_links,
        :co_speakers,
        :proposal_tags,
        :session_format,
        :track,
        :audience_level,
        proposal_answers: :custom_question
      ).find(params[:id])

      @audit_events = AuditEvent.where(
        conference_id: current_conference.id,
        target_type: "Proposal",
        target_id: @proposal.id
      ).recent.limit(5)

      AuditLog.record(action: "proposal.viewed", actor: current_user, target: @proposal, conference: current_conference, request: request)
    end
  end
end
