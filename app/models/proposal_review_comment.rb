class ProposalReviewComment < ApplicationRecord
  REVIEW_ROLES = %w[reviewer organizer owner].freeze

  belongs_to :conference
  belongs_to :proposal
  belongs_to :author, class_name: "User"

  normalizes :body, with: ->(body) { body.to_s.strip }

  validates :body, presence: true, length: { maximum: 2_000 }
  validate :proposal_belongs_to_conference
  validate :author_has_review_access

  private

  def proposal_belongs_to_conference
    return unless proposal && conference

    errors.add(:proposal, "must belong to the comment conference") unless proposal.conference_id == conference_id
  end

  def author_has_review_access
    return unless author && conference
    return if author.user_roles.where(conference: conference, role: REVIEW_ROLES).exists?

    errors.add(:author, "must have review access to the comment conference")
  end
end
