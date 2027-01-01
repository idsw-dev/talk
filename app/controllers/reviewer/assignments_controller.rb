module Reviewer
  class AssignmentsController < BaseController
    before_action :set_assignment

    def show
      if @assignment.status == "submitted" && !organizer?
        redirect_to reviewer_queue_path, alert: "Reopen the submitted review before editing it."
        return
      end

      @assignment.start! if @assignment.status == "assigned"
      @review = @assignment.review || @assignment.build_review
      @proposal = @assignment.proposal
      @blind_review_enabled = current_conference.blind_review_enabled?
      @criteria = @assignment.rubric.rubric_criteria.where(active: true)
      @levels = @assignment.rubric.rubric_levels.order(score: :desc)
      @reviewer_answers = @proposal.proposal_answers.joins(:custom_question).where(custom_questions: { visibility: "reviewer_visible" }).includes(:custom_question)
      AuditLog.record(action: "review_assignment.viewed", actor: current_user, target: @assignment, conference: current_conference, request: request)
    rescue ActiveRecord::RecordInvalid => error
      redirect_to reviewer_queue_path, alert: error.record.errors.full_messages.to_sentence
    end

    def conflict
      @assignment.declare_conflict!(reason: params[:reason])
      AuditLog.record(action: "review_assignment.conflict_declared", actor: current_user, target: @assignment, conference: current_conference, request: request, metadata: { reason: params[:reason] })
      redirect_to reviewer_queue_path, notice: "Conflict recorded. The proposal remains visible in your review pool."
    rescue ActiveRecord::RecordInvalid
      redirect_to reviewer_assignment_path(@assignment), alert: "A submitted review cannot be marked conflicted."
    end

    private

    def set_assignment
      @assignment = current_conference.reviewer_assignments.where(reviewer: current_user).find(params[:id] || params[:assignment_id])
    end
  end
end
