require "test_helper"

class ApiV1ScheduleManagementTest < ActionDispatch::IntegrationTest
  setup do
    Conference.destroy_all
    @conference = Conference.create!(name: "API schedule", slug: "api-schedule", timezone: "Asia/Jakarta")
    @conference.create_cfp_setting!
    @conference.email_templates.create!(template_key: "login_link", subject: "Login", body: "%{login_url}")
    @organizer = User.create!(email: "schedule-api@example.com")
    @organizer.ensure_role!(:organizer, @conference)
    raw_token, = LoginToken.issue!(email: @organizer.email, ip: "127.0.0.1", user_agent: "test")
    get magic_link_path(raw_token)
    UserSession.last.elevate!
  end

  test "organizer manages a schedule rail and items" do
    post api_v1_organizer_schedules_path, params: { schedule: { name: "Conference program" } }, as: :json
    assert_response :created
    schedule_id = response.parsed_body.dig("schedule", "id")
    post api_v1_organizer_schedule_schedule_rails_path(schedule_id), params: { rail: { content: "Room A", starts_at: "2026-11-21T08:00" } }, as: :json
    assert_response :created
    rail_id = response.parsed_body.dig("rail", "id")
    post api_v1_organizer_schedule_schedule_rail_schedule_items_path(schedule_id, rail_id), params: { item: { content: "Opening", duration_minutes: 30, buffer_after_minutes: 5 } }, as: :json
    assert_response :created
    item_id = response.parsed_body.dig("item", "id")
    post api_v1_organizer_schedule_schedule_rail_schedule_items_path(schedule_id, rail_id), params: { item: { content: "Talk", duration_minutes: 20 } }, as: :json
    assert_response :created
    patch api_v1_organizer_schedule_schedule_rail_schedule_item_path(schedule_id, rail_id, item_id), params: { item: { duration_minutes: 25 } }, as: :json
    assert_response :success
    assert_equal "2026-11-21T01:25:00Z", response.parsed_body.dig("item", "ends_at")
    post move_api_v1_organizer_schedule_schedule_rail_schedule_item_path(schedule_id, rail_id, item_id), params: { offset: 1 }, as: :json
    assert_response :success
    get api_v1_organizer_schedule_path(schedule_id), as: :json
    assert_equal [ "Talk", "Opening" ], response.parsed_body.dig("schedule", "rails", 0, "items").pluck("title")
    delete api_v1_organizer_schedule_path(schedule_id), as: :json
    assert_response :no_content
    assert_nil ScheduleRail.find_by(id: rail_id)
  end

  test "API rejects invalid or cross-schedule resources" do
    post api_v1_organizer_schedules_path, params: { schedule: { name: "One" } }, as: :json
    schedule_id = response.parsed_body.dig("schedule", "id")
    post api_v1_organizer_schedule_schedule_rails_path(schedule_id), params: { rail: { content: "Bad", starts_at: "bad" } }, as: :json
    assert_response :unprocessable_entity
    assert_equal "invalid_schedule", response.parsed_body.dig("error", "code")
    rail = @conference.schedule_rails.create!(schedule: @conference.schedules.find(schedule_id), content: "Valid room", starts_at: Time.current.change(min: 0))
    assert_no_difference -> { rail.schedule_slots.count } do
      post api_v1_organizer_schedule_schedule_rail_schedule_items_path(schedule_id, rail), params: { item: { content: "Too short", duration_minutes: 3, buffer_after_minutes: 0 } }, as: :json
    end
    assert_response :unprocessable_entity
    assert_equal "invalid_schedule_item", response.parsed_body.dig("error", "code")
    other = @conference.schedules.create!(name: "Other")
    other_rail = @conference.schedule_rails.create!(schedule: other, content: "Other room", starts_at: Time.current.change(min: 0))
    get api_v1_organizer_schedule_schedule_rail_path(schedule_id, other_rail), as: :json
    assert_response :not_found
    owned_rail = @conference.schedule_rails.create!(schedule: @conference.schedules.find(schedule_id), content: "Owned room", starts_at: Time.current.change(min: 0))
    post api_v1_organizer_schedule_schedule_rail_schedule_items_path(schedule_id, owned_rail.id), params: { item: { proposal_id: 999_999 } }, as: :json
    assert_response :not_found
    reset!
    get api_v1_organizer_schedules_path, as: :json
    assert_response :unauthorized
  end

  test "rail member actions use the nested schedule when record IDs differ" do
    first = @conference.schedules.create!(name: "First")
    schedule = @conference.schedules.create!(name: "Second")
    2.times { |index| @conference.schedule_rails.create!(schedule: first, content: "Offset #{index}", starts_at: Time.zone.parse("2026-11-21 08:00")) }
    rail = @conference.schedule_rails.create!(schedule: schedule, content: "Room B", starts_at: Time.zone.parse("2026-11-21 08:00"))
    assert_not_equal schedule.id, rail.id

    get api_v1_organizer_schedule_schedule_rail_path(schedule, rail), as: :json
    assert_response :success
    patch api_v1_organizer_schedule_schedule_rail_path(schedule, rail), params: { rail: { content: "Room B updated" } }, as: :json
    assert_response :success
    assert_equal "Room B updated", rail.reload.content
    delete api_v1_organizer_schedule_schedule_rail_path(schedule, rail), as: :json
    assert_response :no_content
    assert first.persisted?
  end

  test "API preserves legacy timing for non-timing edits and rejects invalid new timing" do
    schedule = @conference.schedules.create!(name: "Program")
    rail = @conference.schedule_rails.create!(schedule: schedule, content: "Room A", starts_at: Time.zone.parse("2026-11-21 08:00"))
    legacy = rail.schedule_slots.build(content: "Legacy three", duration_minutes: 3, starts_at: rail.starts_at, position: 0)
    legacy.save!(validate: false)

    patch api_v1_organizer_schedule_schedule_rail_schedule_item_path(schedule, rail, legacy), params: { item: { content: "Legacy title" } }, as: :json
    assert_response :success
    assert_equal [ "Legacy title", 3 ], [ legacy.reload.content, legacy.duration_minutes ]
    get api_v1_organizer_schedule_schedule_rail_schedule_items_path(schedule, rail), as: :json
    assert_equal 3, response.parsed_body.dig("items", 0, "duration_minutes")

    post api_v1_organizer_schedule_schedule_rails_path(schedule), params: { rail: { content: "Seconds", starts_at: "2026-11-21T08:05:30" } }, as: :json
    assert_response :unprocessable_entity
    assert_equal "invalid_schedule", response.parsed_body.dig("error", "code")
  end

  test "move accepts only JSON integer offsets and leaves order unchanged" do
    schedule = @conference.schedules.create!(name: "Program")
    rail = @conference.schedule_rails.create!(schedule: schedule, content: "Room A", starts_at: Time.zone.parse("2026-11-21 08:00"))
    first = rail.add_slot(content: "First", duration_minutes: 5)
    rail.add_slot(content: "Second", duration_minutes: 5)

    [ "1", 1.5, true, nil, 0, 2 ].each do |offset|
      post move_api_v1_organizer_schedule_schedule_rail_schedule_item_path(schedule, rail, first), params: { offset: offset }, as: :json
      assert_response :unprocessable_entity
      assert_equal "invalid_move", response.parsed_body.dig("error", "code")
      assert_equal [ "First", "Second" ], rail.schedule_slots.reload.pluck(:content)
    end
  end
  test "API checks saved acceptance on new and reassigned links" do
    schedule = @conference.schedules.create!(name: "Program")
    rail = @conference.schedule_rails.create!(schedule: schedule, content: "Room A", starts_at: Time.zone.parse("2026-11-21 08:00"))
    profile = User.create!(email: "api-speaker@example.com").create_speaker_profile!(name: "Speaker")
    format = @conference.session_formats.create!(name: "Talk", default_duration_minutes: 30)
    talk = @conference.proposals.create!(speaker_profile: profile, session_format: format, title: "Accepted without review")
    talk.update_columns(status: "submitted", decision: "accepted")
    endpoint = api_v1_organizer_schedule_schedule_rail_schedule_items_path(schedule, rail)
    post endpoint, params: { item: { proposal_id: talk.id } }, as: :json
    assert_response :created
    linked = rail.schedule_slots.last
    standalone = rail.add_slot(content: "Break", duration_minutes: 15)
    talk.update_columns(decision: "pending")
    assert_no_difference -> { rail.schedule_slots.count } do
      post endpoint, params: { item: { proposal_id: talk.id } }, as: :json
    end
    assert_response :unprocessable_entity
    patch api_v1_organizer_schedule_schedule_rail_schedule_item_path(schedule, rail, standalone), params: { item: { proposal_id: talk.id } }, as: :json
    assert_response :unprocessable_entity
    assert_nil standalone.reload.proposal_id
    patch api_v1_organizer_schedule_schedule_rail_schedule_item_path(schedule, rail, linked), params: { item: { proposal_id: talk.id, buffer_after_minutes: 5 } }, as: :json
    assert_response :success
    assert_equal talk.id, linked.reload.proposal_id
  end
end
