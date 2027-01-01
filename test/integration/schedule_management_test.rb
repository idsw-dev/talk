require "test_helper"

class ScheduleManagementTest < ActionDispatch::IntegrationTest
  setup do
    Conference.destroy_all
    @conference = Conference.create!(name: "IDSW 2026", slug: "idsw-2026", timezone: "Asia/Jakarta")
    @conference.create_cfp_setting!
    @conference.email_templates.create!(template_key: "login_link", subject: "Login", body: "%{login_url}")
    @organizer = sign_in_as("schedule-organizer@example.com")
    @organizer.ensure_role!(:organizer, @conference)
  end

  test "organizer needs passkey elevation for schedule management" do
    get organizer_schedule_rails_path

    assert_redirected_to new_passkey_verification_path(return_to: organizer_schedule_rails_path)
  end

  test "elevated organizer creates updates reorders and deletes schedule data" do
    UserSession.last.elevate!
    zone = ActiveSupport::TimeZone[@conference.timezone]

    assert_difference -> { @conference.schedule_rails.count }, 1 do
      post organizer_schedule_rails_path, params: { schedule_rail: { content: "Day 1", starts_at: "2026-11-21T08:00" } }
    end
    rail = @conference.schedule_rails.last
    assert_equal zone.parse("2026-11-21 08:00"), rail.starts_at

    post organizer_schedule_rail_schedule_slots_path(rail), params: { schedule_slot: { content: "Registration", duration_minutes: 90, buffer_before_minutes: 0, buffer_after_minutes: 5 } }
    post organizer_schedule_rail_schedule_slots_path(rail), params: { schedule_slot: { content: "Opening", duration_minutes: 30, buffer_before_minutes: 0, buffer_after_minutes: 0 } }
    registration, opening = rail.schedule_slots.reload
    assert_equal zone.parse("2026-11-21 09:35"), opening.starts_at

    patch move_up_organizer_schedule_rail_schedule_slot_path(rail, opening)
    assert_equal [ "Opening", "Registration" ], rail.schedule_slots.reload.pluck(:content)
    assert_equal zone.parse("2026-11-21 08:30"), registration.reload.starts_at

    patch organizer_schedule_rail_schedule_slot_path(rail, opening), params: { schedule_slot: { content: "Welcome", duration_minutes: 20, buffer_before_minutes: 0, buffer_after_minutes: 0 } }
    assert_equal "Welcome", opening.reload.content
    assert_equal zone.parse("2026-11-21 08:20"), registration.reload.starts_at

    assert_difference -> { rail.schedule_slots.count }, -1 do
      delete organizer_schedule_rail_schedule_slot_path(rail, opening)
    end
    assert_equal 0, registration.reload.position
  end

  test "schedule pages do not expose unreviewed talks" do
    UserSession.last.elevate!
    format = @conference.session_formats.create!(name: "Talk", default_duration_minutes: 30)
    speaker = User.create!(email: "speaker@example.com")
    profile = speaker.create_speaker_profile!(name: "Speaker", bio: "Bio", location: "Jakarta")
    @conference.proposals.create!(speaker_profile: profile, title: "Unreviewed proposal", session_format: format)
    rail = @conference.schedule_rails.create!(content: "Day 1", starts_at: Time.current.change(min: 0))

    get new_organizer_schedule_rail_schedule_slot_path(rail)

    assert_response :success
    assert_select "option", text: "Unreviewed proposal", count: 0
    assert_includes response.body, "Only accepted submitted talks are available"
  end

  test "malformed rail datetime returns the form with validation errors" do
    UserSession.last.elevate!
    rail = @conference.schedule_rails.create!(content: "Day 1", starts_at: Time.current.change(min: 0))

    assert_no_difference -> { @conference.schedule_rails.count } do
      post organizer_schedule_rails_path, params: { schedule_rail: { content: "Bad day", starts_at: "2026-99-99" } }
    end
    assert_response :unprocessable_entity
    assert_select "[role='alert']", text: /Starts at is not a valid date and time/

    patch organizer_schedule_rail_path(rail), params: { schedule_rail: { content: "Changed", starts_at: "not-a-date" } }
    assert_response :unprocessable_entity
    assert_select "[role='alert']", text: /Starts at is not a valid date and time/
    assert_equal "Day 1", rail.reload.content
  end

  test "rail form uses five-minute input steps and rejects seconds" do
    UserSession.last.elevate!

    get new_organizer_schedule_rail_path
    assert_response :success
    assert_select "input[name='schedule_rail[starts_at]'][step='300']", count: 1
    assert_no_difference -> { @conference.schedule_rails.count } do
      post organizer_schedule_rails_path, params: { schedule_rail: { content: "Seconds", starts_at: "2026-11-21T08:05:30" } }
    end
    assert_response :unprocessable_entity
    assert_select "[role='alert']", text: /five-minute step/
  end

  test "accepted choices put assigned talks last across conference days and keep the current link" do
    UserSession.last.elevate!
    rail = agenda_rail("Day 1", "2026-11-21 08:00")
    other = agenda_rail("Day 2", "2026-11-22 08:00")
    assigned = agenda_talk("A assigned")
    free = agenda_talk("Z available")
    current = other.add_slot(proposal: assigned)
    pending = agenda_talk("Pending", decision: "pending")
    rejected = agenda_talk("Rejected", decision: "rejected")
    draft = agenda_talk("Draft", status: "draft")

    get new_organizer_schedule_rail_schedule_slot_path(rail)
    assert_response :success
    assert_select "select#schedule_slot_proposal_id option" do |options|
      assert_equal [ "", free.id.to_s, assigned.id.to_s ], options.map { |option| option["value"] }
      assert_equal "A assigned (30 min) — Assigned", options.last.text
    end
    get edit_organizer_schedule_rail_schedule_slot_path(other, current)
    assert_select "option[selected][value='#{assigned.id}']", text: "A assigned (30 min) — Assigned here"

    [ pending, rejected, draft ].each do |talk|
      assert_no_difference -> { rail.schedule_slots.count } do
        post organizer_schedule_rail_schedule_slots_path(rail), params: { schedule_slot: { proposal_id: talk.id } }
      end
      assert_response :unprocessable_entity
      assert_select "[role=alert]", text: /must be an accepted submitted talk/
    end
    # Acceptance needs no review, and duplicate assignment stays allowed.
    [ free, assigned ].each do |talk|
      assert_difference -> { rail.schedule_slots.count } do
        post organizer_schedule_rail_schedule_slots_path(rail), params: { schedule_slot: { proposal_id: talk.id, content: "Ignored", duration_minutes: 999 } }
      end
      assert_response :redirect
      assert_equal [ talk.title, 30 ], [ rail.schedule_slots.last.content, rail.schedule_slots.last.duration_minutes ]
    end
  end

  test "legacy decision changes preserve only the existing link and reject foreign links" do
    UserSession.last.elevate!
    rail = agenda_rail("Day 1", "2026-11-21 08:00")
    talk = agenda_talk("Existing")
    slot = rail.add_slot(proposal: talk)
    talk.update_columns(decision: "rejected")

    get edit_organizer_schedule_rail_schedule_slot_path(rail, slot)
    assert_select "option[selected][value='#{talk.id}']", text: /Assigned here \(no longer eligible\)/
    assert_includes response.body, "You can keep this existing link"
    patch organizer_schedule_rail_schedule_slot_path(rail, slot), params: { schedule_slot: { proposal_id: talk.id, buffer_after_minutes: 5 } }
    assert_response :redirect
    assert_equal talk.id, slot.reload.proposal_id
    assert_equal 5, slot.buffer_after_minutes

    assert_no_difference -> { rail.schedule_slots.count } do
      post organizer_schedule_rail_schedule_slots_path(rail), params: { schedule_slot: { proposal_id: 999_999, content: "Bad", duration_minutes: 30 } }
    end
    assert_response :unprocessable_entity

    fresh = rail.add_slot(content: "Break", duration_minutes: 15)
    patch organizer_schedule_rail_schedule_slot_path(rail, fresh), params: { schedule_slot: { proposal_id: talk.id } }
    assert_response :unprocessable_entity
    assert_nil fresh.reload.proposal_id
    get new_organizer_schedule_rail_schedule_slot_path(rail)
    assert_select "option[value='#{talk.id}']", count: 0

    foreign = Conference.create!(name: "Other", slug: "other", timezone: "Asia/Jakarta")
    foreign_talk = agenda_talk("Foreign", conference: foreign)
    patch organizer_schedule_rail_schedule_slot_path(rail, slot), params: { schedule_slot: { proposal_id: foreign_talk.id } }
    assert_response :unprocessable_entity
    assert_equal talk.id, slot.reload.proposal_id
    assert_includes response.body, "must belong to this conference"

    patch organizer_schedule_rail_schedule_slot_path(rail, slot), params: { schedule_slot: { proposal_id: "", content: "Break", duration_minutes: 15 } }
    assert_response :redirect
    assert_nil slot.reload.proposal_id
    assert_equal "Break", slot.content
  end

  private

  def agenda_rail(content, time)
    @conference.schedule_rails.create!(content: content, starts_at: Time.zone.parse(time))
  end

  def agenda_talk(title, decision: "accepted", status: "submitted", conference: @conference)
    profile = User.find_or_create_by!(email: "agenda-speaker@example.com").speaker_profile ||
      User.find_by!(email: "agenda-speaker@example.com").create_speaker_profile!(name: "Speaker")
    format = conference.session_formats.first || conference.session_formats.create!(name: "Talk", default_duration_minutes: 30)
    talk = conference.proposals.create!(speaker_profile: profile, title: title, session_format: format)
    talk.update_columns(status: status, decision: decision)
    talk
  end


  def sign_in_as(email)
    post session_path, params: { email: email }
    get URI.parse(EmailDelivery.last.body_snapshot).request_uri
    follow_redirect!
    User.find_by!(email: email)
  end
end
