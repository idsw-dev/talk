class AuditEvent < AuditRecord
  serialize :metadata_json, coder: JSON
  serialize :before_snapshot_json, coder: JSON
  serialize :after_snapshot_json, coder: JSON

  scope :recent, -> { order(created_at: :desc) }

  def sensitive_submitted_rating_edit?
    action == "review.submitted_edited"
  end

  # Private rating notes are visible in an audit event only to the organizer
  # who wrote that rating. Other organizers can see that the edit happened.
  def sensitive_snapshots_visible_to?(user)
    sensitive_submitted_rating_edit? && actor_type == "User" && actor_id == user&.id
  end
end
