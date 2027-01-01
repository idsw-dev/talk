module Organizer
  class ReviewProgressController < BaseController
    PER_PAGE = 20

    def show
      @participants = current_conference.review_participants.order(:email)

      all_assignments = current_conference.reviewer_assignments.includes(:reviewer, :review, proposal: :track)
      @assignment_counts = all_assignments.group(:status).count
      @total_assignments = @assignment_counts.values.sum
      @actionable_assignments = @total_assignments - @assignment_counts.fetch("conflicted", 0)
      @submitted_count = @assignment_counts.fetch("submitted", 0)
      @completion_percentage = percentage(@submitted_count, @actionable_assignments)

      submitted_proposals = current_conference.proposals.submitted.includes(
        :track,
        reviewer_assignments: { review: { review_scores: [ :rubric_criterion, :rubric_level ] } }
      ).to_a
      proposal_summaries = submitted_proposals.map { |proposal| ReviewSubmissionSummary.new(proposal) }
      @proposal_count = proposal_summaries.size
      @unreviewed_count = proposal_summaries.count { |summary| summary.submitted_count.zero? }
      @fully_reviewed_count = proposal_summaries.count do |summary|
        summary.actionable_count.positive? && summary.submitted_count == summary.actionable_count
      end
      @split_decision_count = proposal_summaries.count { |summary| summary.signal == :split }

      @recommendation_counts = Review::RECOMMENDATIONS.index_with { 0 }.merge(
        Review.joins(:reviewer_assignment)
          .where(reviewer_assignments: { conference_id: current_conference.id, status: "submitted" })
          .group(:recommendation).count
      )
      @recommendation_total = @recommendation_counts.values.sum
      @score_distribution = RubricLevel.joins(review_scores: { review: :reviewer_assignment })
        .where(reviewer_assignments: { conference_id: current_conference.id, status: "submitted" })
        .group(:label, :score).count
        .sort_by { |(label_score, _count)| -label_score.last }
      @score_total = @score_distribution.sum(&:last)

      @tracks = current_conference.tracks.active
      @score_levels = RubricLevel.joins(:rubric).where(rubrics: { conference_id: current_conference.id }).distinct.order(score: :desc)
      @reviewer_progress = current_conference.reviewer_assignments.group(:reviewer_id, :status).count
      @participant_roles = current_conference.user_roles.where(user: @participants, role: ProposalReviewComment::REVIEW_ROLES)
        .group_by(&:user_id).transform_values { |roles| roles.map(&:role) }

      proposals = filtered_proposals
      @total_filtered = proposals.count
      @total_pages = [ (@total_filtered.to_f / PER_PAGE).ceil, 1 ].max
      @page = normalized_page(@total_pages)
      @range_start = @total_filtered.zero? ? 0 : ((@page - 1) * PER_PAGE) + 1
      @range_end = [ @page * PER_PAGE, @total_filtered ].min
      @pagination_params = request.query_parameters.except("page")
      @proposal_summaries = proposals
        .includes(
          :track,
          :session_format,
          reviewer_assignments: { review: { review_scores: [ :rubric_criterion, :rubric_level ] } }
        )
        .order(:title)
        .offset((@page - 1) * PER_PAGE)
        .limit(PER_PAGE)
        .map { |proposal| ReviewSubmissionSummary.new(proposal) }
    rescue ArgumentError
      redirect_to organizer_review_progress_path, alert: "Minimum average must be a number."
    end

    private

    def filtered_proposals
      proposals = current_conference.proposals.submitted
      proposals = proposals.where(track_id: params[:track_id]) if params[:track_id].present?

      assignments = current_conference.reviewer_assignments
      assignment_filter_active = false

      if params[:status].present?
        assignments = assignments.where(status: params[:status])
        assignment_filter_active = true
      end
      if params[:reviewer_id].present?
        assignments = assignments.where(reviewer_id: params[:reviewer_id])
        assignment_filter_active = true
      end
      if params[:recommendation].present?
        assignments = assignments.joins(:review).where(reviews: { recommendation: params[:recommendation] })
        assignment_filter_active = true
      end
      if params[:score_level_id].present?
        assignments = assignments.joins(review: :review_scores).where(review_scores: { rubric_level_id: params[:score_level_id] })
        assignment_filter_active = true
      end
      if params[:completion].present?
        complete_ids = current_conference.reviewer_assignments.where.not(status: "conflicted").group(:reviewer_id)
          .having("SUM(CASE WHEN status = 'submitted' THEN 1 ELSE 0 END) = COUNT(*)").select(:reviewer_id)
        assignments = params[:completion] == "complete" ? assignments.where(reviewer_id: complete_ids) : assignments.where.not(reviewer_id: complete_ids)
        assignment_filter_active = true
      end
      if params[:minimum_average].present?
        minimum = Float(params[:minimum_average])
        matching_assignment_ids = assignments.joins(review: { review_scores: :rubric_level })
          .group("reviewer_assignments.id")
          .having("AVG(rubric_levels.score) >= ?", minimum)
          .select(:id)
        assignments = current_conference.reviewer_assignments.where(id: matching_assignment_ids)
        assignment_filter_active = true
      end

      proposals = proposals.where(id: assignments.select(:proposal_id)) if assignment_filter_active
      proposals.distinct
    end

    def normalized_page(total_pages)
      page = Integer(params[:page].presence || 1, 10)
      page.clamp(1, total_pages)
    rescue ArgumentError
      1
    end

    def percentage(numerator, denominator)
      denominator.positive? ? (numerator * 100.0 / denominator).round : 0
    end
  end
end
