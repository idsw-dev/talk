class UserRole < ApplicationRecord
  ROLES = %w[speaker owner organizer reviewer program_lead].freeze
  PASSKEY_PROTECTED_ROLES = %w[owner organizer program_lead].freeze

  belongs_to :user
  belongs_to :conference

  validates :role, inclusion: { in: ROLES }
  validates :role, uniqueness: { scope: [ :user_id, :conference_id ] }

  after_create :provision_review_pool, if: -> { role.in?(ReviewPoolProvisioner::REVIEW_ROLES) }
  before_destroy :preserve_last_owner
  before_destroy :preserve_last_organizer_capable_membership
  before_update :preserve_last_owner, if: -> { role_in_database == "owner" && role != "owner" }
  before_update :preserve_last_organizer_capable_membership,
    if: -> { role_in_database.in?(%w[owner organizer]) && !role.in?(%w[owner organizer]) }

  private

  def provision_review_pool
    ReviewPoolProvisioner.for_reviewer!(conference: conference, reviewer: user)
  end

  def preserve_last_owner
    return unless role_in_database == "owner"
    return if destroyed_by_association

    conference.with_lock do
      if conference.user_roles.where(role: "owner").where.not(id: id).none?
        errors.add(:base, "The last owner cannot be removed or demoted")
        throw :abort
      end
    end
  end

  def preserve_last_organizer_capable_membership
    return unless role_in_database.in?(%w[owner organizer])
    return if destroyed_by_association

    conference.with_lock do
      if conference.user_roles.where(role: %w[owner organizer]).where.not(id: id).none?
        errors.add(:base, "The last organizer-capable membership cannot be removed")
        throw :abort
      end
    end
  end
end
