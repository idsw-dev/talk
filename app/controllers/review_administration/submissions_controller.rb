module ReviewAdministration
  class SubmissionsController < BaseController
    def index
      @reviewer_count = current_conference.review_participants.count
      @tracks = current_conference.tracks.active
      @proposals = current_conference.proposals.submitted.includes(
        :track,
        :session_format,
        reviewer_assignments: { review: { review_scores: [ :rubric_criterion, :rubric_level ] } }
      ).order(:title).to_a

      @proposals.select! { |proposal| proposal.track_id.to_s == params[:track_id] } if params[:track_id].present?
      @proposals.select! { |proposal| proposal.title.downcase.include?(params[:query].to_s.downcase) } if params[:query].present?
      @proposals.select! { |proposal| matches_coverage?(proposal, params[:coverage]) } if params[:coverage].present?
      @proposals.select! { |proposal| matches_signal?(proposal, params[:signal]) } if params[:signal].present?
    end

    def show
      @proposal = current_conference.proposals.submitted.includes(
        :track,
        :session_format,
        :audience_level,
        :co_speakers,
        :proposal_links,
        speaker_profile: :user,
        proposal_answers: :custom_question,
        reviewer_assignments: [ :reviewer, :rubric, { review: { review_scores: [ :rubric_criterion, :rubric_level ] } } ]
      ).find(params[:id])
      @assignments = @proposal.reviewer_assignments.sort_by { |assignment| assignment.reviewer.email }
      @submitted_reviews = @assignments.filter_map { |assignment| assignment.review if assignment.status == "submitted" }
      @criteria = @assignments.flat_map { |assignment| assignment.rubric.rubric_criteria.select(&:active?) }.uniq(&:id).sort_by(&:position)
      @comments = current_conference.proposal_review_comments.where(proposal: @proposal).includes(:author).order(:created_at)
      @comment = ProposalReviewComment.new
      @review_signal = review_signal(@proposal)
      @score_spread = score_spread(@submitted_reviews)
      @reviewer_answers = @proposal.proposal_answers.select { |answer| answer.custom_question.visibility == "reviewer_visible" }
      @blind_review_enabled = current_conference.blind_review_enabled?
      @my_assignment = @assignments.find { |assignment| assignment.reviewer_id == current_user.id }
      @edited_assignments = @assignments.select(&:edited_review_pending?)
    end

    private

    def submitted_reviews(proposal)
      proposal.reviewer_assignments.filter_map { |assignment| assignment.review if assignment.status == "submitted" }
    end

    def matches_coverage?(proposal, coverage)
      submitted_count = submitted_reviews(proposal).size
      actionable_count = proposal.reviewer_assignments.count { |assignment| assignment.status != "conflicted" }

      case coverage
      when "none" then submitted_count.zero?
      when "incomplete" then submitted_count < actionable_count
      when "complete" then actionable_count.positive? && submitted_count == actionable_count
      else true
      end
    end

    def matches_signal?(proposal, signal)
      case signal
      when "split" then review_signal(proposal) == :split
      when "mixed" then %i[split mixed].include?(review_signal(proposal))
      when "discuss" then submitted_reviews(proposal).any? { |review| review.recommendation == "discuss" }
      else true
      end
    end

    def review_signal(proposal)
      recommendations = submitted_reviews(proposal).map(&:recommendation).compact.uniq
      return :none if recommendations.empty?
      return :single if recommendations.one?

      positive = recommendations.any? { |value| %w[accept lean_accept].include?(value) }
      negative = recommendations.any? { |value| %w[lean_reject reject].include?(value) }
      positive && negative ? :split : :mixed
    end

    def score_spread(reviews)
      averages = reviews.filter_map(&:average_score)
      averages.size > 1 ? averages.max - averages.min : 0
    end
  end
end
