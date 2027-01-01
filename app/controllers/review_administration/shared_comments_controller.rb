module ReviewAdministration
  class SharedCommentsController < BaseController
    def create
      proposal = current_conference.proposals.submitted.find(params[:submission_id])
      comment = current_conference.proposal_review_comments.build(
        proposal: proposal,
        author: current_user,
        body: comment_params[:body]
      )

      if comment.save
        AuditLog.record(action: "proposal_review_comment.created", actor: current_user, target: comment, conference: current_conference, request: request)
        redirect_to review_administration_submission_path(proposal, anchor: "shared-discussion"), notice: "Shared comment added."
      else
        redirect_to review_administration_submission_path(proposal, anchor: "shared-discussion"), alert: comment.errors.full_messages.to_sentence
      end
    end

    private

    def comment_params
      params.require(:proposal_review_comment).permit(:body)
    end
  end
end
