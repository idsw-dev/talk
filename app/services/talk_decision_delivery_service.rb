class TalkDecisionDeliveryService
  TEMPLATE_KEYS = {
    "generic" => "talk_generic",
    "accepted" => "talk_accepted",
    "rejected" => "talk_rejected"
  }.freeze

  DEFAULT_TEMPLATES = {
    "talk_generic" => {
      subject: "Update about %{proposal_title}",
      body: "Hello %{speaker_name},\n\nHere is an update about %{proposal_title} for %{conference_name}.\n\nThank you."
    },
    "talk_accepted" => {
      subject: "Your talk was accepted for %{conference_name}",
      body: "Hello %{speaker_name},\n\nYour talk %{proposal_title} was accepted for %{conference_name}. Confirm your participation within two days: %{confirmation_url}\n\nThank you."
    },
    "talk_rejected" => {
      subject: "Update about %{proposal_title}",
      body: "Hello %{speaker_name},\n\nThank you for proposing %{proposal_title} to %{conference_name}. We cannot include it in this program.\n\nThank you."
    }
  }.freeze

  class DuplicateDelivery < StandardError; end
  class WrongDecision < StandardError; end

  def self.ensure_templates!(conference)
    DEFAULT_TEMPLATES.each do |key, attributes|
      conference.email_templates.find_or_create_by!(template_key: key) { |template| template.assign_attributes(attributes) }
    end
  end

  def self.send!(proposal:, decision:)
    new(proposal: proposal, decision: decision).send!
  end

  def self.email_type(proposal)
    return "generic" if proposal.invitation_response_label.present?

    proposal.decision if proposal.decided?
  end

  def self.preview_reason(proposal:)
    new(proposal: proposal, decision: proposal.decision).preview_reason
  end

  def self.test!(conference:, organizer:, decision:)
    ensure_templates!(conference)
    template_key = TEMPLATE_KEYS.fetch(decision)
    EmailDelivery.transaction do
      delivery = EmailDeliveryService.prepare!(
        conference: conference,
        template_key: template_key,
        recipient_email: organizer.email,
        variables: test_variables(conference: conference, organizer: organizer),
        deliverable: nil
      )
      delivery.update!(metadata_json: delivery.metadata_json.merge("organizer_test" => true))
      EmailDeliveryJob.perform_later(delivery)
      delivery
    end
  end

  def self.test_variables(conference:, organizer:)
    {
      "speaker_name" => organizer.email,
      "proposal_title" => "Test talk title",
      "conference_name" => conference.name,
      "confirmation_url" => "This is a test. No confirmation link was created."
    }
  end

  def initialize(proposal:, decision:)
    @proposal = proposal
    @decision = decision
  end

  def preview_reason
    return "Save a decision first" unless TEMPLATE_KEYS.key?(email_type)
    return "Author has an accepted submission" if email_type == "rejected" && proposal.author_accepted_submissions.exists?
    if (delivery = existing_delivery)
      return "Retry the failed generic email from Email deliveries" if email_type == "generic" && delivery.failed?
      return "Email is already pending or was sent"
    end
    if email_type == "accepted" && proposal.talk_invitations.where(delivered_at: nil, confirmed_at: nil, invalidated_at: nil).exists?
      return "Retry the failed acceptance email before sending a new invitation"
    end

    nil
  end

  def send!
    self.class.ensure_templates!(proposal.conference)
    proposal.with_lock do
      proposal.reload
      raise WrongDecision, "The proposal is not #{decision}" unless proposal.decision == decision
      raise WrongDecision, "Save a decision first" unless email_type
      existing = existing_delivery
      if email_type == "rejected" && proposal.author_accepted_submissions.exists? &&
          !(existing && (existing.status == "sent" || existing.root_delivery.provider_accepted_at?))
        delivery = proposal.email_deliveries.where(template_key: "talk_rejected", status: "skipped").order(:id).last
        delivery ||= EmailDeliveryService.prepare!(**delivery_attributes)
        return delivery.skip_rejection!(EmailDelivery::ACCEPTED_AUTHOR_REASON)
      end
      raise DuplicateDelivery, "A #{decision} email is already pending or was sent" if existing

      if email_type == "accepted"
        pending_invitation = proposal.talk_invitations.where(delivered_at: nil, confirmed_at: nil, invalidated_at: nil).first
        if pending_invitation
          raise DuplicateDelivery, "Retry the failed acceptance email before sending a new invitation"
        end

        invitation, token = TalkInvitation.create_with_token!(proposal: proposal)
        delivery = enqueue(invitation: invitation, confirmation_url: confirmation_url(token))
        invitation.update!(email_delivery: delivery)
        delivery
      else
        enqueue
      end
    end
  rescue ActiveRecord::RecordNotUnique
    raise DuplicateDelivery, "A #{decision} email is already pending or was sent"
  end

  private

  attr_reader :proposal, :decision

  def email_type
    self.class.email_type(proposal)
  end

  def existing_delivery
    scope = EmailDelivery.where(template_key: TEMPLATE_KEYS.fetch(email_type))
    scope = if email_type == "generic"
      scope.where(status: %w[pending sent failed])
    else
      scope.where(status: %w[pending sent])
    end
    if email_type == "accepted"
      scope.where(deliverable: proposal.talk_invitations.where(invalidated_at: nil, confirmed_at: nil)).first
    else
      scope.find_by(deliverable: proposal)
    end
  end

  def enqueue(invitation: nil, confirmation_url: nil)
    EmailDeliveryService.enqueue!(**delivery_attributes(invitation: invitation, confirmation_url: confirmation_url))
  end

  def delivery_attributes(invitation: nil, confirmation_url: nil)
    {
      conference: proposal.conference,
      template_key: TEMPLATE_KEYS.fetch(email_type),
      recipient_email: proposal.speaker_profile.user.email,
      variables: {
        "speaker_name" => proposal.speaker_profile.name,
        "proposal_title" => proposal.title,
        "conference_name" => proposal.conference.name,
        "confirmation_url" => confirmation_url.to_s
      },
      deliverable: invitation || proposal
    }
  end

  def confirmation_url(token)
    Rails.application.routes.url_helpers.talk_invitation_url(token: token, host: default_host)
  end

  def default_host
    Rails.application.config.action_mailer.default_url_options[:host] || "localhost"
  end
end
