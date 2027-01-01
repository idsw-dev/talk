module Reviewer
  class QueuesController < BaseController
    def show
      @rubric = current_conference.active_rubric
      @assignments = @rubric ? ReviewerAssignment.open_pool_for(conference: current_conference, reviewer: current_user) : []
      @queue_items = @assignments.map do |assignment|
        [ assignment, ReviewSubmissionSummary.new(assignment.proposal) ]
      end
      @unsubmitted_assignments = @assignments.select(&:unsubmitted_review?)
      @blind_review_enabled = current_conference.blind_review_enabled?
    end
  end
end
