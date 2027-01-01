class EmailTemplate < ApplicationRecord
  KEYS = %w[login_link submission_confirmation co_speaker_submission_confirmation reviewer_invitation privileged_invitation security_notification organizer_submission_received organizer_submission_updated organizer_submission_retracted talk_accepted talk_rejected talk_generic organizer_invitation_response].freeze

  belongs_to :conference

  validates :template_key, inclusion: { in: KEYS }, uniqueness: { scope: :conference_id }
  validates :subject, :body, presence: true
  validate :acceptance_body_has_confirmation_url

  private

  def acceptance_body_has_confirmation_url
    return unless template_key == "talk_accepted" && !body.to_s.include?("%{confirmation_url}")

    errors.add(:body, "must include %{confirmation_url} for speaker confirmation")
  end
end
