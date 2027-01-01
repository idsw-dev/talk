module Api
  module V1
    class RatingsController < BaseController
      def update
        write_rating(submit: false)
      end

      def submit
        write_rating(submit: true)
      end

      def reopen
        unless reopen_allowed?
          return render_error(:unprocessable_entity, "organizer_rating_reopen_forbidden", "Submitted organizer ratings must be updated in place.")
        end

        assignment = rating_assignment
        review = assignment.review || raise(ActiveRecord::RecordNotFound)
        before_snapshot = review.submission_snapshot
        assignment.reopen_review!
        AuditLog.record(
          action: "review.reopened",
          actor: current_user,
          target: review,
          conference: current_conference,
          request: request,
          before_snapshot: before_snapshot,
          after_snapshot: review.reload.submission_snapshot
        )
        render json: { rating: rating_json(review) }
      rescue ActiveRecord::RecordInvalid
        render_error(:unprocessable_entity, "invalid_rating", "Only a submitted rating can be reopened.")
      end

      private

      def write_rating(submit:)
        assignment = rating_assignment
        before_snapshot = assignment.review&.submitted_edit_snapshot if allow_submitted_edit?
        result = ReviewWriter.new(
          assignment: assignment,
          attributes: rating_attributes,
          scores: rating_scores,
          allow_submitted_edit: allow_submitted_edit?
        ).call!(submit: submit, after_submitted_edit: submitted_edit_audit(before_snapshot))
        review = result.review

        AuditLog.record(
          action: result.submitted_edit ? "review.submitted_edited" : (submit ? (result.resubmitted ? "review.resubmitted" : "review.submitted") : "review.draft_saved"),
          actor: current_user,
          target: review,
          conference: current_conference,
          request: request,
          metadata: { recommendation: review.recommendation, score_count: review.review_scores.size },
          after_snapshot: review.submission_snapshot
        ) unless result.submitted_edit

        render json: { rating: rating_json(review) }, status: result.created ? :created : :ok
      rescue ReviewWriter::InvalidScores => error
        render_error(:unprocessable_entity, "invalid_scores", error.message, details: error.details)
      rescue ActiveRecord::RecordInvalid => error
        render_error(:unprocessable_entity, "invalid_rating", "The rating is invalid.", details: error.record.errors.to_hash(true))
      rescue AuditLog::WriteFailed
        render_error(:service_unavailable, "audit_unavailable", "The rating was not changed because its audit record could not be saved.")
      end

      def rating_attributes
        params.require(:rating).permit(:recommendation, :private_notes, :committee_comments)
      end

      def rating_scores
        scores = params.require(:rating).fetch(:scores, {})
        return scores.each_pair.to_h if scores.is_a?(ActionController::Parameters)
        return scores.to_h if scores.is_a?(Hash)

        raise ActionController::ParameterMissing, "rating.scores must be a JSON object"
      end

      def rating_json(review)
        {
          id: review.id,
          status: review.status,
          recommendation: review.recommendation,
          private_notes: review.private_notes,
          committee_comments: review.committee_comments,
          submitted_at: review.submitted_at,
          scores: review.review_scores.includes(:rubric_criterion, :rubric_level).map do |score|
            {
              criterion_id: score.rubric_criterion_id,
              criterion: score.rubric_criterion.name,
              level_id: score.rubric_level_id,
              level: score.rubric_level.label,
              score: score.rubric_level.score
            }
          end
        }
      end

      def allow_submitted_edit?
        false
      end

      def reopen_allowed?
        true
      end

      def submitted_edit_audit(before_snapshot)
        return unless allow_submitted_edit? && before_snapshot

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
end
