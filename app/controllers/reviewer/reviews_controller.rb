module Reviewer
  class ReviewsController < BaseController
    before_action :set_assignment

    def update
      save_review(submit: false)
    end

    def submit
      save_review(submit: true)
    end

    def reopen
      if organizer? && @assignment.organizer_owned_rating?
        redirect_to reviewer_queue_path, alert: "Submitted organizer ratings must be updated in place.", status: :see_other
        return
      end

      review = @assignment.review || raise(ActiveRecord::RecordNotFound)
      before_snapshot = review.submission_snapshot
      @assignment.reopen_review!
      AuditLog.record(
        action: "review.reopened",
        actor: current_user,
        target: review,
        conference: current_conference,
        request: request,
        before_snapshot: before_snapshot,
        after_snapshot: review.reload.submission_snapshot
      )
      redirect_to reviewer_assignment_path(@assignment), notice: "Submitted review reopened for editing.", status: :see_other
    rescue ActiveRecord::RecordInvalid
      redirect_to reviewer_queue_path, alert: "Only a submitted review can be reopened.", status: :see_other
    end

    private

    def set_assignment
      @assignment = current_conference.reviewer_assignments.where(reviewer: current_user).find(params[:assignment_id])
    end

    def save_review(submit:)
      before_snapshot = @assignment.review&.submitted_edit_snapshot if organizer?
      result = ReviewWriter.new(
        assignment: @assignment,
        attributes: review_params,
        scores: score_params,
        allow_submitted_edit: organizer?
      ).call!(submit: submit, after_submitted_edit: submitted_edit_audit(before_snapshot))
      review = result.review

      action = submit ? (result.resubmitted ? "review.resubmitted" : "review.submitted") : "review.draft_saved"
      AuditLog.record(action: action, actor: current_user, target: review, conference: current_conference, request: request, metadata: { recommendation: review.recommendation, score_count: review.review_scores.size }, after_snapshot: review.submission_snapshot) unless result.submitted_edit
      notice = result.submitted_edit ? "Submitted rating updated." : (submit ? (result.resubmitted ? "Updated review submitted." : "Review submitted.") : "Review draft saved.")
      redirect_to((result.submitted_edit || submit) ? reviewer_queue_path : reviewer_assignment_path(@assignment), notice: notice, status: :see_other)
    rescue ActiveRecord::RecordInvalid => error
      redirect_to reviewer_assignment_path(@assignment), alert: error.record.errors.full_messages.to_sentence, status: :see_other
    rescue ReviewWriter::InvalidScores => error
      redirect_to reviewer_assignment_path(@assignment), alert: error.message, status: :see_other
    rescue AuditLog::WriteFailed
      redirect_to reviewer_assignment_path(@assignment), alert: "The rating was not changed because its audit record could not be saved.", status: :see_other
    end

    def review_params
      params.require(:review).permit(:recommendation, :private_notes, :committee_comments)
    end

    def score_params
      params.fetch(:scores, ActionController::Parameters.new).each_pair.to_h
    end

    def submitted_edit_audit(before_snapshot)
      return unless organizer? && before_snapshot

      lambda do |review|
        AuditLog.record!(
          action: "review.submitted_edited",
          actor: current_user,
          target: review,
          conference: current_conference,
          request: request,
          metadata: { recommendation: review.recommendation, score_count: review.review_scores.size },
          before_snapshot: before_snapshot,
          after_snapshot: review.submitted_edit_snapshot,
          complete: true
        )
      end
    end
  end
end
