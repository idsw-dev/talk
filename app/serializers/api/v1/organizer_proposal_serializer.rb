module Api
  module V1
    class OrganizerProposalSerializer < ProposalSerializer
      def initialize(proposal, rating: nil)
        @proposal = proposal
        @rating = rating
      end

      def as_json(*)
        profile = proposal.speaker_profile
        {
          id: proposal.id,
          status: proposal.status,
          organizer_decision: proposal.decision,
          title: proposal.title,
          abstract: proposal.abstract,
          excerpt_summary: proposal.excerpt_summary,
          audience: proposal.audience,
          key_takeaways: proposal.key_takeaways,
          submitted_at: proposal.submitted_at,
          updated_at: proposal.updated_at,
          review_state: proposal.review_state,
          identity_revealed_at: proposal.identity_revealed_at,
          track: named_reference(proposal.track),
          session_format: named_reference(proposal.session_format),
          audience_level: named_reference(proposal.audience_level),
          speaker: {
            id: profile.id,
            name: profile.name,
            email: profile.user.email,
            bio: profile.bio,
            affiliation: profile.affiliation,
            job_title: profile.job_title,
            location: profile.location,
            timezone: profile.timezone,
            website_url: profile.website_url,
            social_url: profile.social_url,
            organizer_notes: profile.organizer_notes
          },
          co_speakers: proposal.co_speakers.map do |speaker|
            { id: speaker.id, name: speaker.name, email: speaker.email, bio: speaker.bio, affiliation: speaker.affiliation }
          end,
          supporting_links: proposal.proposal_links.map { |link| { id: link.id, label: link.label, url: link.url } },
          tags: proposal.proposal_tags.map { |tag| { id: tag.id, name: tag.name } },
          answers: proposal.proposal_answers.map do |answer|
            {
              question_id: answer.custom_question_id,
              question: answer.custom_question.label,
              visibility: answer.custom_question.visibility,
              value: answer.value
            }
          end,
          rating: rating_json(rating)
        }
      end

      private

      attr_reader :proposal, :rating
    end
  end
end
