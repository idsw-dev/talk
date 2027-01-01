class TalkInvitationResponse < ApplicationRecord
  belongs_to :talk_invitation
  has_many :email_deliveries, as: :deliverable, dependent: :nullify

  validates :decision, inclusion: { in: %w[accepted rejected] }
  validates :responded_at, presence: true

  after_create_commit :dispatch_notification

  def label
    "invitation #{decision}"
  end

  def prepare_notification!
    conference = talk_invitation.proposal.conference
    return if conference.submission_notification_email.blank?

    template = conference.email_templates.find_or_create_by!(template_key: "organizer_invitation_response") do |record|
      record.subject = "%{response}: %{proposal_title}"
      record.body = "A speaker response was recorded for %{conference_name}.\n\nTalk: %{proposal_title}\nResponse: %{response}\nRecorded: %{event_time}"
    end
    delivery = EmailDeliveryService.prepare!(
      conference: conference, template_key: template.template_key,
      recipient_email: conference.submission_notification_email,
      variables: { conference_name: conference.name, proposal_title: talk_invitation.proposal.title,
                   response: label, event_time: responded_at.to_fs(:long) },
      deliverable: self
    )
    delivery.update!(metadata_json: { "from_email" => ENV.fetch("DEFAULT_FROM_EMAIL", conference.contact_email.presence || "noreply@example.com") })
    delivery
  end

  def dispatch_notification
    delivery = email_deliveries.find_by(status: "pending")
    EmailDeliveryJob.perform_later(delivery) if delivery
  rescue StandardError => error
    # The recurring reconciler recovers the committed outbox if enqueue fails.
    Rails.logger.warn("Invitation response notification dispatch failed: #{error.class}")
  end
end
