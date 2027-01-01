class Conference < ApplicationRecord
  REQUIRED_EMAIL_TEMPLATE_KEYS = %w[login_link submission_confirmation co_speaker_submission_confirmation].freeze

  has_one :cfp_setting, dependent: :destroy
  has_many :tracks, -> { order(:position, :name) }, dependent: :destroy
  has_many :session_formats, -> { order(:position, :name) }, dependent: :destroy
  has_many :audience_levels, -> { order(:position, :name) }, dependent: :destroy
  has_many :proposal_tags, -> { order(:position, :name) }, dependent: :destroy
  has_many :custom_questions, -> { order(:position, :created_at) }, dependent: :destroy
  has_many :incoming_emails, dependent: :destroy
  has_many :organizer_push_subscriptions, dependent: :destroy
  has_many :speaker_mailing_lists, dependent: :destroy
  has_many :email_templates, dependent: :destroy
  has_many :email_deliveries, dependent: :nullify
  has_many :proposals, dependent: :destroy
  has_many :user_roles, dependent: :destroy
  has_many :rubrics, dependent: :destroy
  has_many :reviewer_assignments, dependent: :destroy
  has_many :proposal_review_comments, dependent: :destroy
  has_many :privileged_invitations, dependent: :destroy
  has_many :api_keys, dependent: :destroy
  has_many :schedule_rails, -> { order(:starts_at, :id) }, dependent: :destroy
  has_many :schedules, dependent: :destroy

  has_many :reviewer_roles, -> { where(role: "reviewer") }, class_name: "UserRole"
  has_many :reviewers, through: :reviewer_roles, source: :user

  def review_participants
    reviewer_ids = user_roles.where(role: "reviewer").select(:user_id)
    assigned_reviewer_ids = reviewer_assignments.select(:reviewer_id)
    User.where(id: reviewer_ids).or(User.where(id: assigned_reviewer_ids))
  end

  normalizes :inbound_email_address, with: ->(email) { email.to_s.strip.downcase.presence }
  validates :inbound_email_address, format: { with: URI::MailTo::EMAIL_REGEXP }, uniqueness: true, allow_nil: true

  normalizes :submission_notification_email, with: ->(email) { email.to_s.strip.downcase.presence }

  # Blind review is the schema default, so a missing CFP setting stays blind.
  def blind_review_enabled?
    cfp_setting.nil? || cfp_setting.blind_review_enabled?
  end

  def active_rubric
    rubrics.active.order(created_at: :desc).first
  end

  validates :name, :slug, :timezone, presence: true
  validates :slug, uniqueness: true
  validates :submission_notification_email, format: { with: URI::MailTo::EMAIL_REGEXP }, allow_blank: true

  before_validation :normalize_slug
  before_save :reset_inbox_activation, if: :will_save_change_to_inbound_email_address?

  def self.current
    order(:created_at).first
  end

  def published?
    cfp_setting&.published_at.present?
  end

  def cfp_open?(at = Time.current)
    return false unless published?

    opens = cfp_setting.opens_at
    closes = cfp_setting.closes_at
    (opens.blank? || opens <= at) && (closes.blank? || closes >= at)
  end

  def cfp_closed?(at = Time.current)
    cfp_setting&.closes_at.present? && cfp_setting.closes_at < at
  end

  def cfp_deadline_approaching?(at = Time.current)
    deadline = cfp_setting&.closes_at
    deadline.present? && deadline >= at && deadline < at + 7.days
  end

  def setup_checklist
    [
      {
        key: :conference_basics,
        label: "Conference basics",
        complete: name.present? && slug.present? && timezone.present? && contact_email.present?,
        detail: "Name, slug, timezone, and contact email are required."
      },
      {
        key: :cfp_dates,
        label: "CFP dates",
        complete: cfp_setting&.opens_at.present? && cfp_setting&.closes_at.present? && cfp_setting.valid?,
        detail: "Opening and closing dates must be present and valid."
      },
      {
        key: :tracks,
        label: "Tracks",
        complete: tracks.active.exists?,
        detail: "At least one active track is required."
      },
      {
        key: :formats,
        label: "Session formats",
        complete: session_formats.active.exists?,
        detail: "At least one active session format is required."
      },
      {
        key: :audience_levels,
        label: "Audience levels",
        complete: audience_levels.active.exists?,
        detail: "At least one active audience level is required."
      },
      {
        key: :email_templates,
        label: "Email templates",
        complete: missing_email_template_keys.empty?,
        detail: "Required templates: #{REQUIRED_EMAIL_TEMPLATE_KEYS.join(", ")}."
      }
    ]
  end

  def publish_blockers
    setup_checklist.reject { |item| item[:complete] }.map { |item| item[:label] }
  end

  def publishable?
    publish_blockers.empty?
  end

  def missing_email_template_keys
    present_keys = email_templates.where(template_key: REQUIRED_EMAIL_TEMPLATE_KEYS, active: true)
      .where.not(subject: [ nil, "" ])
      .where.not(body: [ nil, "" ])
      .pluck(:template_key)
    REQUIRED_EMAIL_TEMPLATE_KEYS - present_keys
  end

  private

  def reset_inbox_activation
    self.inbox_receiving_started_at = inbound_email_address.present? ? Time.current : nil
    self.inbox_last_synced_at = nil
    self.inbox_sync_error = nil
  end

  def normalize_slug
    self.slug = name.to_s.parameterize if slug.blank? && name.present?
  end
end
