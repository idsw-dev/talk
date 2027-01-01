conference = Conference.find_or_create_by!(slug: "indonesia-software-conference-2026") do |record|
  record.name = "Indonesia Software Conference 2026"
  record.description = "The biggest community-led developer conference in Indonesia."
  record.starts_on = Date.new(2026, 11, 21)
  record.ends_on = Date.new(2026, 11, 22)
  record.location_name = "Jakarta, Indonesia"
  record.timezone = "Asia/Jakarta"
  record.contact_email = ENV.fetch("DEFAULT_FROM_EMAIL", "organizers@idsw.example")
end

conference.create_cfp_setting!(
  opens_at: Time.zone.local(2026, 6, 1, 9, 0),
  closes_at: Time.zone.local(2026, 9, 30, 23, 59),
  edit_deadline_at: Time.zone.local(2026, 9, 30, 23, 59),
  public_title: "The Biggest Community-Led Developer Conference in Indonesia",
  public_intro: "Submit practical talks, workshops, and technical stories for the IDSW community.",
  eligibility_notes: "We welcome proposals from practitioners, researchers, maintainers, and builders at every career stage.",
  review_process_notes: "Reviewers evaluate proposal content before speaker identity is revealed at shortlist.",
  published_at: Time.current
) unless conference.cfp_setting

[
  "AI Engineering",
  "Web Platform",
  "Cloud and Infrastructure",
  "Developer Tools"
].each_with_index { |name, index| conference.tracks.find_or_create_by!(name: name) { |record| record.position = index } }

[
  [ "Talk", 25 ],
  [ "Workshop", 90 ],
  [ "Panel", 45 ],
  [ "Lightning Talk", 10 ]
].each_with_index do |(name, duration), index|
  conference.session_formats.find_or_create_by!(name: name) do |record|
    record.default_duration_minutes = duration
    record.position = index
  end
end

[
  "Beginner",
  "Intermediate",
  "Advanced"
].each_with_index { |name, index| conference.audience_levels.find_or_create_by!(name: name) { |record| record.position = index } }

[
  "AI",
  "Backend",
  "Frontend",
  "Architecture",
  "Open Source"
].each_with_index { |name, index| conference.proposal_tags.find_or_create_by!(name: name) { |record| record.position = index } }

question = conference.custom_questions.find_or_create_by!(label: "What should attendees know before joining this session?") do |record|
  record.question_type = "long_text"
  record.help_text = "Mention expected background knowledge or prerequisites."
  record.visibility = "reviewer_visible"
  record.required = false
  record.position = 0
end
question.save!(validate: false) if question.new_record?

[
  [ "login_link", "Your IDSW Talks sign-in link", "Open this link to sign in: %{login_url}\n\nThis link expires at %{expires_at}." ],
  [ "submission_confirmation", "Proposal received: %{proposal_title}", "Hi %{speaker_name},\n\nYour proposal \"%{proposal_title}\" was received. You can edit it until the CFP closes." ],
  [ "co_speaker_submission_confirmation", "You were added to: %{proposal_title}", "Hi %{speaker_name},\n\nYou were listed as a co-speaker on \"%{proposal_title}\" for IDSW Talks." ],
  [ "organizer_submission_received", "New proposal: %{proposal_title}", "A proposal was submitted to %{conference_name}.\n\nTitle: %{proposal_title}\nSpeaker: %{speaker_name} (%{speaker_email})\nSubmitted: %{event_time}" ],
  [ "organizer_submission_updated", "Proposal updated: %{proposal_title}", "A submitted proposal was edited for %{conference_name}.\n\nTitle: %{proposal_title}\nSpeaker: %{speaker_name} (%{speaker_email})\nUpdated: %{event_time}" ],
  [ "organizer_submission_retracted", "Proposal retracted: %{proposal_title}", "A proposal was retracted from %{conference_name}.\n\nTitle: %{proposal_title}\nSpeaker: %{speaker_name} (%{speaker_email})\nRetracted: %{event_time}" ],
  [ "reviewer_invitation", "Review proposals for %{conference_name}", "You were invited to review proposals for %{conference_name}. Sign in: %{review_url}\n\nThis link expires at %{expires_at}." ]
].each do |key, subject, body|
  conference.email_templates.find_or_create_by!(template_key: key) do |record|
    record.subject = subject
    record.body = body
  end
end

organizer_email = ENV.fetch("ORGANIZER_EMAIL", "organizer@example.com")
organizer = User.find_or_create_by!(email: organizer_email)
organizer.ensure_role!(:organizer, conference)
