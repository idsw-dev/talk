class TalkInvitation < ApplicationRecord
  TOKEN_BYTES = 32

  has_one :speaker_response, class_name: "TalkInvitationResponse", dependent: :destroy

  belongs_to :proposal
  belongs_to :email_delivery, optional: true
  has_many :email_deliveries, as: :deliverable, dependent: :nullify

  validates :token_digest, presence: true, uniqueness: true

  def self.create_with_token!(proposal:)
    token = SecureRandom.urlsafe_base64(TOKEN_BYTES)
    invitation = proposal.talk_invitations.create!(token_digest: digest(token))
    [ invitation, token ]
  end

  def self.find_by_token(token)
    find_by(token_digest: digest(token.to_s))
  end

  def self.expire_due!
    where("expires_at <= ?", Time.current).where(confirmed_at: nil, invalidated_at: nil).find_each(&:expire!)
  end

  def self.reconcile_sent_deliveries!
    EmailDelivery.where(deliverable_type: name, status: "sent").find_each do |delivery|
      invitation = delivery.deliverable
      invitation.mark_delivered!(sent_at: delivery.sent_at) if invitation && invitation.delivered_at.nil?
    end
  end

  def active?
    delivered_at.present? && confirmed_at.nil? && invalidated_at.nil? && expires_at.present? && expires_at > Time.current
  end

  def displayable?
    active? || response_label.present?
  end

  def ready_for_delivery?
    delivered_at.nil? && confirmed_at.nil? && invalidated_at.nil? && proposal.decision == "accepted"
  end

  def retryable_delivery?(delivery)
    delivery.failed? && ready_for_delivery? && latest_delivery == delivery
  end

  def mark_delivered!(sent_at: Time.current)
    proposal.with_lock do
      with_lock do
        return unless ready_for_delivery?

        sent_time = sent_at || Time.current
        update!(delivered_at: sent_time, expires_at: sent_time + 2.days)
        expire_if_due!
      end
    end
  end

  def response_label
    speaker_response&.label || ("invitation accepted" if confirmed_at?)
  end

  def expired?
    delivered_at.present? && expires_at.present? && expires_at <= Time.current && response_label.nil? &&
      (invalidated_at.nil? || invalidated_at >= expires_at)
  end

  def status_label
    return response_label if response_label.present?
    return "invitation expired" if expired?
    return "invitation cancelled" if invalidated_at?
    return "invitation pending" if active?

    "invitation email pending"
  end

  # Only owner-scoped views use this token. Reuse the original email link and
  # verify that it belongs to this invitation before rendering local POST forms.
  def response_token
    return unless active?

    url = email_delivery&.root_delivery&.variables_json&.fetch("confirmation_url", nil)
    return if url.blank?

    token = URI.parse(url).path.match(%r{\A/talk_invitations/([A-Za-z0-9_-]+)\z})&.captures&.first
    token if token.present? && self.class.digest(token) == token_digest
  rescue URI::InvalidURIError
    nil
  end

  def confirm!
    respond!("accepted")
  end

  def respond!(decision)
    raise ArgumentError, "Invalid invitation response" unless decision.in?(%w[accepted rejected])

    proposal.with_lock do
      with_lock do
        expire_if_due!
        return false if response_label.present?
        return false unless active?
        return false unless proposal.decision == "accepted"

        response = create_speaker_response!(decision: decision, responded_at: Time.current)
        if decision == "accepted"
          update!(confirmed_at: response.responded_at)
        else
          update!(invalidated_at: response.responded_at)
        end
        response.prepare_notification!
        true
      end
    end
  end

  def expire!
    proposal.with_lock do
      with_lock do
        expire_if_due!
      end
    end
  end

  def invalidate!
    with_lock { update!(invalidated_at: Time.current) if invalidated_at.nil? && confirmed_at.nil? }
  end

  def latest_delivery
    email_deliveries.order(:created_at, :id).last
  end

  private

  def expire_if_due!
    return false unless delivered_at.present? && expires_at.present? && expires_at <= Time.current && confirmed_at.nil? && invalidated_at.nil?

    update!(invalidated_at: Time.current)
    proposal.update_columns(decision: "rejected", decided_at: Time.current, updated_at: Time.current)
    AuditLog.record(action: "talk_invitation.expired", target: self, conference: proposal.conference, metadata: { invitation_id: id, proposal_id: proposal.id, automatic_rejection: true })
    true
  end

  def self.digest(token)
    Digest::SHA256.hexdigest(token)
  end
end
