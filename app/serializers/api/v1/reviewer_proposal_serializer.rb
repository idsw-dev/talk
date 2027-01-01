module Api
  module V1
    class ReviewerProposalSerializer < ProposalSerializer
      def initialize(assignment, blind_review_enabled:)
        @assignment = assignment
        @proposal = assignment.proposal
        @blind_review_enabled = blind_review_enabled
      end

      def as_json(*)
        {
          id: proposal.id,
          assignment_id: assignment.id,
          assignment_status: assignment.status,
          title: proposal.title,
          abstract: proposal.abstract,
          excerpt_summary: proposal.excerpt_summary,
          audience: proposal.audience,
          key_takeaways: proposal.key_takeaways,
          track: named_reference(proposal.track),
          session_format: named_reference(proposal.session_format),
          audience_level: named_reference(proposal.audience_level),
          tags: proposal.proposal_tags.map { |tag| { id: tag.id, name: tag.name } },
          reviewer_answers: reviewer_answers,
          supporting_links: supporting_links,
          rating: rating_json
        }
      end

      private

      attr_reader :assignment, :proposal, :blind_review_enabled

      def reviewer_answers
        proposal.proposal_answers.filter_map do |answer|
          next unless answer.custom_question.visibility == "reviewer_visible"

          { question_id: answer.custom_question_id, question: answer.custom_question.label, value: answer.value }
        end
      end

      def supporting_links
        return [] if blind_review_enabled

        proposal.proposal_links.map { |link| { id: link.id, label: link.label, url: link.url } }
      end

      def rating_json = super(assignment.review)
    end
  end
end
