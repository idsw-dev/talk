class ReviewPoolProvisioner
  REVIEW_ROLES = %w[reviewer organizer owner].freeze

  def self.for_reviewer!(conference:, reviewer:, rubric: conference.active_rubric)
    return unless rubric

    conference.proposals.submitted.find_each do |proposal|
      conference.reviewer_assignments.find_or_create_by!(proposal: proposal, reviewer: reviewer) do |assignment|
        assignment.rubric = rubric
      end
    end
  end

  def self.for_proposal!(proposal:)
    rubric = proposal.conference.active_rubric
    return unless rubric

    eligible_reviewers(proposal.conference).find_each do |reviewer|
      proposal.conference.reviewer_assignments.find_or_create_by!(proposal: proposal, reviewer: reviewer) do |assignment|
        assignment.rubric = rubric
      end
    end
  end

  def self.for_conference!(conference:, rubric: conference.active_rubric)
    return unless rubric

    eligible_reviewers(conference).find_each do |reviewer|
      for_reviewer!(conference: conference, reviewer: reviewer, rubric: rubric)
    end
  end

  def self.eligible_reviewers(conference)
    User.joins(:user_roles)
      .where(user_roles: { conference_id: conference.id, role: REVIEW_ROLES })
      .distinct
  end

  private_class_method :eligible_reviewers
end
