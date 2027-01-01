module ProgramLead
  class ProposalsController < BaseController
    before_action :set_proposal

    def shortlist
      operation = PasskeyOperation.shortlist(@proposal)
      return unless require_fresh_step_up!(operation, return_to: program_lead_comparison_path)
      @proposal.shortlist!
      AuditLog.record(action: "proposal.shortlisted", actor: current_user, target: @proposal, conference: current_conference, request: request)
      redirect_to program_lead_comparison_path, notice: "Proposal shortlisted."
    end

    def reveal_identity
      operation = PasskeyOperation.identity_reveal(@proposal)
      return unless require_fresh_step_up!(operation, return_to: program_lead_comparison_path)
      unless @proposal.review_state == "shortlisted"
        redirect_to program_lead_comparison_path, alert: "Shortlist the proposal before revealing identity."
        return
      end
      @proposal.reveal_identity!
      AuditLog.record(action: "proposal.identity_revealed", actor: current_user, target: @proposal, conference: current_conference, request: request)
      redirect_to program_lead_comparison_path, notice: "Speaker identity revealed for this proposal."
    end

    private

    def set_proposal
      @proposal = current_conference.proposals.submitted.find(params[:id])
    end
  end
end
