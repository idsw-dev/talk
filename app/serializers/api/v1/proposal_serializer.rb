module Api
  module V1
    class ProposalSerializer
      private

      def named_reference(record)
        { id: record.id, name: record.name } if record
      end

      def rating_json(review)
        return nil unless review

        {
          id: review.id,
          status: review.status,
          recommendation: review.recommendation,
          private_notes: review.private_notes,
          committee_comments: review.committee_comments,
          submitted_at: review.submitted_at,
          scores: review.review_scores.map do |score|
            { criterion_id: score.rubric_criterion_id, level_id: score.rubric_level_id }
          end
        }
      end
    end
  end
end
