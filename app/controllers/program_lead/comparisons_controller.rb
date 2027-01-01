module ProgramLead
  class ComparisonsController < BaseController
    def show
      @proposals = current_conference.proposals.submitted.includes(:track, :session_format, reviewer_assignments: { review: { review_scores: :rubric_level } }).order(:title)
      @track_coverage = @proposals.group_by { |proposal| proposal.track&.name || "No track" }.transform_values do |proposals|
        { proposals: proposals.size, submitted_reviews: proposals.sum { |proposal| proposal.reviewer_assignments.count { |assignment| assignment.status == "submitted" } } }
      end
    end
  end
end
