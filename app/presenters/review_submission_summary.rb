class ReviewSubmissionSummary
  POSITIVE_RECOMMENDATIONS = %w[accept lean_accept].freeze
  NEGATIVE_RECOMMENDATIONS = %w[lean_reject reject].freeze

  attr_reader :proposal

  def initialize(proposal)
    @proposal = proposal
  end

  def assignments
    @assignments ||= proposal.reviewer_assignments.to_a
  end

  def assigned_count
    assignments.size
  end

  def submitted_count
    status_count("submitted")
  end

  def in_progress_count
    status_count("in_progress")
  end

  def waiting_count
    status_count("assigned")
  end

  def conflict_count
    status_count("conflicted")
  end

  def actionable_count
    assigned_count - conflict_count
  end

  def completion_percentage
    actionable_count.positive? ? (submitted_count * 100.0 / actionable_count).round : 0
  end

  def submitted_reviews
    @submitted_reviews ||= assignments.filter_map do |assignment|
      assignment.review if assignment.status == "submitted"
    end
  end

  def recommendation_counts
    @recommendation_counts ||= submitted_reviews.map(&:recommendation).compact.tally
  end

  def recommendation_mix
    return "No recommendations" if recommendation_counts.empty?

    Review::RECOMMENDATIONS.filter_map do |recommendation|
      count = recommendation_counts[recommendation]
      "#{recommendation.humanize} #{count}" if count
    end.join(" · ")
  end

  def criterion_scores
    @criterion_scores ||= submitted_reviews
      .flat_map { |review| review.review_scores.to_a }
      .group_by { |score| [ score.rubric_criterion.position, score.rubric_criterion.name ] }
      .sort_by { |(position, _name), _scores| position }
      .to_h do |(_position, name), scores|
        values = scores.map { |score| score.rubric_level.score }
        [ name, score_range(values) ]
      end
  end

  def average_score
    averages = submitted_reviews.filter_map(&:average_score)
    averages.sum.fdiv(averages.size) if averages.any?
  end

  def review_average_range
    averages = submitted_reviews.filter_map(&:average_score)
    score_range(averages)
  end

  def signal
    recommendations = recommendation_counts.keys
    positive = recommendations.intersect?(POSITIVE_RECOMMENDATIONS)
    negative = recommendations.intersect?(NEGATIVE_RECOMMENDATIONS)

    return :split if positive && negative
    return :mixed if recommendations.many?
    return :conflict if conflict_count.positive?

    :aligned
  end

  def signal_label
    case signal
    when :split then "Split decision"
    when :mixed then "Mixed recommendations"
    when :conflict then "Conflict declared"
    else "No disagreement"
    end
  end

  private

  def status_count(status)
    @status_counts ||= assignments.map(&:status).tally
    @status_counts.fetch(status, 0)
  end

  def score_range(values)
    return if values.empty?
    return format_score(values.first) if values.one? || values.min == values.max

    "#{format_score(values.min)}–#{format_score(values.max)}"
  end

  def format_score(value)
    value.to_f == value.to_i ? value.to_i.to_s : format("%.1f", value)
  end
end
