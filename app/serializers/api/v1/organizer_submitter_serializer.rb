module Api
  module V1
    class OrganizerSubmitterSerializer
      def initialize(profile, conference:)
        @profile = profile
        @conference = conference
      end

      def as_json(*)
        {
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
          organizer_notes: profile.organizer_notes,
          proposals: submitted_proposals.map do |proposal|
            { id: proposal.id, title: proposal.title, track: proposal.track&.name, session_format: proposal.session_format&.name, organizer_decision: proposal.decision }
          end
        }
      end

      private

      attr_reader :profile, :conference

      def submitted_proposals
        profile.proposals.select do |proposal|
          proposal.conference_id == conference.id && proposal.submitted?
        end
      end
    end
  end
end
