class OrganizerSubmissionNotification
  EVENTS = {
    submitted: {
      template_key: "organizer_submission_received",
      subject: "New proposal: %{proposal_title}",
      body: "A proposal was submitted to %{conference_name}.\n\nTitle: %{proposal_title}\nSpeaker: %{speaker_name} (%{speaker_email})\nSubmitted: %{event_time}"
    },
    updated: {
      template_key: "organizer_submission_updated",
      subject: "Proposal updated: %{proposal_title}",
      body: "A submitted proposal was edited for %{conference_name}.\n\nTitle: %{proposal_title}\nSpeaker: %{speaker_name} (%{speaker_email})\nUpdated: %{event_time}"
    },
    retracted: {
      template_key: "organizer_submission_retracted",
      subject: "Proposal retracted: %{proposal_title}",
      body: "A proposal was retracted from %{conference_name}.\n\nTitle: %{proposal_title}\nSpeaker: %{speaker_name} (%{speaker_email})\nRetracted: %{event_time}"
    }
  }.freeze

  def self.enqueue!(proposal:, event:)
    recipient_email = proposal.conference.submission_notification_email
    return if recipient_email.blank?

    configuration = EVENTS.fetch(event)
    template = proposal.conference.email_templates.find_or_create_by!(template_key: configuration[:template_key]) do |record|
      record.subject = configuration[:subject]
      record.body = configuration[:body]
    end
    speaker_identity = if proposal.conference.cfp_setting&.blind_review_enabled?
      { speaker_name: "Hidden during blind review", speaker_email: "hidden" }
    else
      { speaker_name: proposal.speaker_profile.name, speaker_email: proposal.speaker_profile.user.email }
    end

    EmailDeliveryService.enqueue!(
      conference: proposal.conference,
      template_key: template.template_key,
      recipient_email: recipient_email,
      variables: {
        conference_name: proposal.conference.name,
        proposal_title: proposal.title,
        event_time: Time.current.to_fs(:long)
      }.merge(speaker_identity),
      deliverable: proposal
    )
  rescue StandardError => error
    Rails.logger.warn("Organizer submission notification queue failed: #{error.class}")
    nil
  end
end
