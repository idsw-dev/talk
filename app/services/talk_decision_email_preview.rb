# Read-only snapshot of the selected talks. Never prepare deliveries or invitations here.
class TalkDecisionEmailPreview
  attr_reader :proposals, :rows

  def initialize(proposals)
    @proposals = proposals.sort_by(&:id)
    @rows = @proposals.map do |proposal|
      user = proposal.speaker_profile.user
      type = TalkDecisionDeliveryService.email_type(proposal)
      key = TalkDecisionDeliveryService::TEMPLATE_KEYS[type]
      template = proposal.conference.email_templates.find_by(template_key: key) if key
      defaults = TalkDecisionDeliveryService::DEFAULT_TEMPLATES[key] || {}
      variables = { "speaker_name" => proposal.speaker_profile.name, "proposal_title" => proposal.title,
        "conference_name" => proposal.conference.name,
        "confirmation_url" => type == "accepted" ? "[Secure confirmation link created when sent]" : "" }
      render = ->(text) { variables.reduce(text.to_s) { |value, (name, replacement)| value.gsub("%{#{name}}", replacement) } }
      {
        "id" => proposal.id, "title" => proposal.title, "decision" => proposal.decision,
        "email_type" => type, "template_key" => key,
        "subject" => render.call(template&.subject || defaults[:subject]),
        "body" => render.call(template&.body || defaults[:body]),
        "invitation_response" => proposal.invitation_response_label,
        "user_id" => user.id, "email" => user.email,
        "decided_at" => proposal.decided_at&.iso8601(6),
        "invitation_ids" => proposal.talk_invitations.order(:id).pluck(:id),
        "delivery_ids" => proposal.email_deliveries.order(:id).pluck(:id),
        "reason" => TalkDecisionDeliveryService.preview_reason(proposal: proposal)
      }
    end
  end

  def eligible
    rows.select { |row| row["reason"].nil? }
  end

  def skipped
    rows.reject { |row| row["reason"].nil? }
  end

  def user_count(items = eligible)
    items.map { |row| row.fetch("user_id") }.uniq.count
  end

  def for_decision(decision)
    eligible.select { |row| row["email_type"] == decision }
  end
end
