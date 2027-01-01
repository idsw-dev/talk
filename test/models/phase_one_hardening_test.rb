require "test_helper"

class PhaseOneHardeningTest < ActiveSupport::TestCase
  test "conference publish blockers require setup essentials" do
    conference = Conference.create!(name: "Blocked Conf", slug: "blocked-conf", timezone: "Asia/Jakarta")

    assert_includes conference.publish_blockers, "Conference basics"
    assert_includes conference.publish_blockers, "CFP dates"

    conference.update!(contact_email: "organizer@example.com")
    conference.create_cfp_setting!(opens_at: 1.day.ago, closes_at: 1.month.from_now)
    conference.tracks.create!(name: "AI")
    conference.session_formats.create!(name: "Talk", default_duration_minutes: 25)
    conference.audience_levels.create!(name: "Intermediate")
    EmailTemplate::KEYS.each do |key|
      body = key == "talk_accepted" ? "Body %{confirmation_url}" : "Body"
      conference.email_templates.create!(template_key: key, subject: "Subject", body: body)
    end

    assert_empty conference.publish_blockers
  end

  test "proposal draft allows blank title but still enforces link limit" do
    conference = complete_conference("link-limit-conf")
    speaker_profile = User.create!(email: "speaker-link-limit@example.com").ensure_speaker_profile!
    proposal = conference.proposals.build(speaker_profile: speaker_profile, title: "")

    6.times do |index|
      proposal.proposal_links.build(url: "https://example.com/#{index}", label: "Link #{index}", position: index)
    end

    assert_not proposal.valid?
    assert_includes proposal.errors[:proposal_links], "are limited to 5"
    assert_empty proposal.errors[:title]
  end

  test "ready to submit is derived from current proposal profile and required answers" do
    conference = Conference.create!(name: "Ready CFP", slug: "ready-cfp", timezone: "Asia/Jakarta")
    format = conference.session_formats.create!(name: "Talk", default_duration_minutes: 25)
    track = conference.tracks.create!(name: "Engineering")
    level = conference.audience_levels.create!(name: "Intermediate")
    question = conference.custom_questions.create!(label: "Why now?", question_type: "short_text", visibility: "reviewer_visible", required: true)
    profile = User.create!(email: "ready-model@example.com").create_speaker_profile!(name: "Ready Model", bio: "A bio", location: "Jakarta")
    proposal = conference.proposals.create!(
      speaker_profile: profile,
      title: "A complete proposal",
      abstract: "Complete abstract",
      excerpt_summary: "Complete summary",
      session_format: format,
      track: track,
      audience_level: level,
      audience: "Developers",
      key_takeaways: "Useful lessons"
    )

    assert_not proposal.ready_to_submit?

    proposal.proposal_answers.create!(custom_question: question, answer_text: "It matters now")
    assert proposal.reload.ready_to_submit?

    profile.update!(bio: "")
    assert_not proposal.reload.ready_to_submit?

    profile.update!(bio: "A bio")
    proposal.reload.update!(status: "submitted", submitted_at: Time.current)
    assert_not proposal.ready_to_submit?
  end

  test "deadline timing is inclusive at closing and starts inside seven days" do
    conference = Conference.create!(name: "Boundary CFP", slug: "boundary-cfp", timezone: "Asia/Jakarta")
    deadline = Time.zone.local(2026, 10, 8, 12, 0, 0)
    conference.create_cfp_setting!(opens_at: deadline - 1.month, closes_at: deadline, published_at: deadline - 1.month)

    assert conference.cfp_open?(deadline)
    assert_not conference.cfp_closed?(deadline)
    assert_not conference.cfp_deadline_approaching?(deadline - 7.days)
    assert conference.cfp_deadline_approaching?(deadline - 7.days + 1.second)
    assert conference.cfp_deadline_approaching?(deadline)
    assert conference.cfp_closed?(deadline + 1.second)
    assert_not conference.cfp_deadline_approaching?(deadline + 1.second)
  end

  test "submission notification email must be a valid email address" do
    conference = complete_conference("notification-email-conf")
    conference.submission_notification_email = "not-an-email"

    assert_not conference.valid?
    assert_includes conference.errors[:submission_notification_email], "is invalid"
  end

  test "select custom questions require active options" do
    conference = complete_conference("question-options-conf")
    question = conference.custom_questions.build(label: "Choose one", question_type: "single_select", visibility: "reviewer_visible")

    assert_not question.valid?
    assert_includes question.errors.full_messages.to_sentence, "Select questions need at least one option"

    question.custom_question_options.build(label: "Inactive", active: false)
    assert_not question.valid?

    question.custom_question_options.first.active = true
    assert question.valid?
  end

  private

  def complete_conference(slug)
    Conference.create!(
      name: slug.titleize,
      slug: slug,
      timezone: "Asia/Jakarta",
      contact_email: "organizer@example.com"
    )
  end
end
