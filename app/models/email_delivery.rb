class EmailDelivery < ApplicationRecord
  MODES = %w[simulate real].freeze
  STATUSES = %w[pending sent failed skipped].freeze
  ACCEPTED_AUTHOR_REASON = "This author has an accepted submission".freeze

  belongs_to :conference, optional: true
  belongs_to :deliverable, polymorphic: true, optional: true
  belongs_to :retry_of, class_name: "EmailDelivery", optional: true
  has_many :retry_attempts, class_name: "EmailDelivery", foreign_key: :retry_of_id, dependent: :nullify

  serialize :provider_result_json, coder: JSON
  serialize :metadata_json, coder: JSON
  serialize :variables_json, coder: JSON

  validates :template_key, :recipient_email, :subject, :body_snapshot, :delivery_mode, presence: true
  validates :delivery_mode, inclusion: { in: MODES }
  validates :status, inclusion: { in: STATUSES }
  validates :recipient_email, format: { with: URI::MailTo::EMAIL_REGEXP }

  scope :recent, -> { order(created_at: :desc) }

  def pending_or_sent?
    status.in?(%w[pending sent])
  end

  def failed?
    status == "failed"
  end

  def skipped?
    status == "skipped"
  end

  # Organizer test messages have no deliverable and intentionally bypass this
  # recipient rule. Never infer an author from a recipient or display name.
  def rejection_proposal
    deliverable if template_key == "talk_rejected" && deliverable.is_a?(Proposal)
  end

  def rejection_skip_reason
    return unless template_key == "talk_rejected"
    proposal = rejection_proposal
    return if proposal.nil? && metadata_json["organizer_test"] == true
    return "The rejection proposal is no longer available" unless proposal
    return "The proposal is no longer rejected" unless proposal.reload.decision == "rejected"
    return "The rejection proposal belongs to another conference" unless conference_id == proposal.conference_id

    ACCEPTED_AUTHOR_REASON if proposal.author_accepted_submissions.exists?
  end

  def skip_rejection!(reason)
    return self if status == "sent" || root_delivery.provider_accepted_at?

    accepted_ids = rejection_proposal&.author_accepted_submissions&.ids || []
    update!(status: "skipped", failed_at: nil, error_message: reason,
      metadata_json: metadata_json.merge("skip_reason" => reason, "accepted_proposal_ids" => accepted_ids))
    self
  end

  def accepted_submission_references
    ids = Array(metadata_json["accepted_proposal_ids"])
    if skipped?
      talks = conference ? conference.proposals.where(id: ids).index_by(&:id) : {}
      ids.map { |id| [ id, talks[id] ] }
    else
      return [] unless rejection_proposal&.conference_id == conference_id

      rejection_proposal&.author_accepted_submissions&.map { |talk| [ talk.id, talk ] } || []
    end
  end

  def claim_active?
    delivery_claim_token.present? && delivery_claim_expires_at.present? && delivery_claim_expires_at > Time.current
  end

  def latest_attempt
    retry_attempts.order(:created_at, :id).last&.latest_attempt || self
  end

  def provider_retry_window_expired?
    root = root_delivery
    delivery_mode == "real" && root.first_provider_attempt_at.present? && root.first_provider_attempt_at <= 23.hours.ago
  end

  # Resend retains keys for 24 hours. Leave one hour for request and clock delay.
  def response_retry_window_expired?
    deliverable_type == "TalkInvitationResponse" && provider_retry_window_expired?
  end

  def root_delivery
    retry_of ? retry_of.root_delivery : self
  end
end
