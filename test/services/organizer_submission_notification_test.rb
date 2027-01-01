require "test_helper"

class OrganizerSubmissionNotificationTest < ActiveSupport::TestCase
  test "non-blind notifications include speaker identity" do
    conference = Conference.create!(
      name: "Non-blind Conference",
      slug: "non-blind-notification-#{SecureRandom.hex(4)}",
      timezone: "Asia/Jakarta",
      submission_notification_email: "organizers@example.com"
    )
    conference.create_cfp_setting!(blind_review_enabled: false)
    user = User.create!(email: "visible-speaker@example.com")
    profile = user.create_speaker_profile!(name: "Visible Speaker")
    proposal = conference.proposals.create!(speaker_profile: profile, title: "Visible proposal")

    OrganizerSubmissionNotification.enqueue!(proposal: proposal, event: :submitted)

    delivery = EmailDelivery.find_by!(template_key: "organizer_submission_received", deliverable: proposal)
    assert_includes delivery.body_snapshot, "Visible Speaker"
    assert_includes delivery.body_snapshot, "visible-speaker@example.com"
    assert_includes delivery.variables_json.to_json, "Visible Speaker"
    assert_includes delivery.variables_json.to_json, "visible-speaker@example.com"
  end
end
