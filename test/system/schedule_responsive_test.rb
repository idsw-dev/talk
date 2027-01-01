require "application_system_test_case"

class ScheduleResponsiveTest < ApplicationSystemTestCase
  setup do
    Conference.destroy_all
    @conference = Conference.create!(name: "IDSW 2026", slug: "idsw-2026", timezone: "Asia/Jakarta")
    @conference.create_cfp_setting!
    @conference.email_templates.create!(template_key: "login_link", subject: "Login", body: "%{login_url}")
    organizer = User.create!(email: "schedule-qa@example.com")
    organizer.ensure_role!(:organizer, @conference)
    raw_token, = LoginToken.issue!(email: organizer.email, ip: "127.0.0.1", user_agent: "system test")
    visit magic_link_path(raw_token)
    UserSession.last.elevate!
    zone = ActiveSupport::TimeZone[@conference.timezone]
    @rail = @conference.schedule_rails.create!(content: "Day 1", starts_at: zone.parse("2026-11-21 08:00"))
    [ [ "Registration and attendee check-in desk", 90, 0 ], [ "Opening and community welcome", 30, 0 ], [ "Sponsor Talk", 20, 5 ], [ "Keynote Talk 1", 45, 5 ], [ "Regular Talk 1", 30, 0 ], [ "Lunch Break", 60, 0 ], [ "Regular Talk 2", 30, 5 ], [ "Regular Talk 3", 30, 0 ], [ "Coffee Break", 15, 0 ], [ "Regular Talk 4", 30, 5 ], [ "Keynote Talk 2", 45, 5 ], [ "Discussion Panel", 60, 0 ] ].each do |content, duration, buffer_after|
      @rail.add_slot(content: content, duration_minutes: duration, buffer_after_minutes: buffer_after)
    end
    @rail.recalculate!
    @second_rail = @conference.schedule_rails.create!(content: "Room B", starts_at: zone.parse("2026-11-21 08:00"))
    speaker = User.create!(email: "timetable-speaker@example.com")
    profile = speaker.create_speaker_profile!(name: "Timetable Speaker")
    format = @conference.session_formats.create!(name: "Talk", default_duration_minutes: 5)
    proposal = @conference.proposals.create!(speaker_profile: profile, title: "Designing resilient systems for distributed teams and reliable services", session_format: format)
    proposal.update_columns(status: "submitted", decision: "accepted", submitted_at: Time.current)
    rubric = @conference.rubrics.build(name: "Timetable rubric")
    rubric.rubric_criteria.build(name: "Clarity")
    rubric.rubric_levels.build(label: "Strong", score: 4)
    rubric.rubric_levels.build(label: "Weak", score: 1)
    rubric.save!
    reviewer = User.create!(email: "timetable-reviewer@example.com")
    reviewer.ensure_role!(:reviewer, @conference)
    assignment = @conference.reviewer_assignments.find_by!(proposal: proposal, reviewer: reviewer, rubric: rubric)
    review = assignment.create_review!
    review.update_column(:status, "submitted")
    @second_rail.add_slot(proposal: proposal, content: "Ignored", duration_minutes: 5)
    @second_rail.add_slot(content: "A long custom five minute title must fit in this compact direct timetable block", duration_minutes: 5, buffer_after_minutes: 5)
    @second_rail.add_slot(content: "Five minute question", duration_minutes: 5)
    @second_rail.add_slot(content: "Five minute reset", duration_minutes: 5, buffer_after_minutes: 5)
    @second_rail.add_slot(content: "Ten minute workshop", duration_minutes: 10)
    @second_rail.recalculate!
  end

  teardown do
    page.driver.browser.execute_cdp("Emulation.clearDeviceMetricsOverride")
  end

  test "Day 1 schedule is clear on desktop and mobile" do
    set_viewport(1440, 1000)
    visit organizer_schedule_rails_path
    assert_text "08:00–09:30"
    assert_text "Designing resilient systems for distributed teams and reliable services"
    assert_text "A long custom five minute title must fit in this compact direct timetable block"
    assert_text "Five minute question"
    assert_text "Five minute reset"
    assert_text "Ten minute workshop"
    assert_selector ".schedule-timetable-rail", count: 2
    assert_selector ".timetable-slot", count: 17
    assert_no_selector ".timetable-short-slot-marker"
    assert_no_selector ".schedule-timetable-short-slots"
    assert_no_selector ".schedule-timetable-details"
    assert_selector ".schedule-timetable-rail[aria-label='Day 1 timetable'] .timetable-slot-title", text: "Registration and attendee check-in desk"
    assert_selector ".schedule-timetable-rail[aria-label='Room B timetable'] .timetable-slot-title", text: "Designing resilient systems for distributed teams and reliable services"
    assert_timetable_titles_are_readable
    assert_expanded_short_titles
    assert_equal [ [ 0, 5 ], [ 5, 5 ], [ 15, 5 ], [ 20, 5 ], [ 30, 10 ] ], page.evaluate_script("Array.from(document.querySelectorAll(\".schedule-timetable-rail[aria-label='Room B timetable'] .timetable-slot\")).map((slot) => [Number(slot.dataset.startMinute), Number(slot.dataset.durationMinutes)])")
    assert page.evaluate_script("(() => { const slots = Array.from(document.querySelectorAll(\".schedule-timetable-rail[aria-label='Room B timetable'] .timetable-slot\")); return slots.every((slot, index) => index === 0 || slots[index - 1].getBoundingClientRect().bottom <= slot.getBoundingClientRect().top) })()")
    assert page.evaluate_script("(() => { const label = document.querySelector('.schedule-timetable-times span'); const timetable = document.querySelector('.schedule-timetable-scroll'); return label.getBoundingClientRect().top >= timetable.getBoundingClientRect().top })()")
    assert_operator page.evaluate_script("document.documentElement.scrollWidth"), :<=, page.evaluate_script("window.innerWidth")
    save_screenshot(File.join(ENV.fetch("SCHEDULE_SCREENSHOT_DIR"), "schedule-desktop.png")) if ENV["SCHEDULE_SCREENSHOT_DIR"]
    find("[data-schedule-copy-target='trigger']").click
    save_screenshot(File.join(ENV.fetch("SCHEDULE_SCREENSHOT_DIR"), "schedule-copy-menu-desktop.png")) if ENV["SCHEDULE_SCREENSHOT_DIR"]
    find("[data-schedule-copy-target='trigger']").click
    page.execute_script("Array.from(document.querySelectorAll('.timetable-slot-title')).find((title) => title.textContent === 'A long custom five minute title must fit in this compact direct timetable block').scrollIntoView({ block: 'center' })")
    save_screenshot(File.join(ENV.fetch("SCHEDULE_SCREENSHOT_DIR"), "schedule-short-slots-desktop.png")) if ENV["SCHEDULE_SCREENSHOT_DIR"]

    set_viewport(390, 844)
    assert_selector ".schedule-timetable", visible: :visible
    assert_selector ".schedule-timetable-rail[aria-label='Day 1 timetable'] .timetable-slot-title", text: "Registration and attendee check-in desk"
    assert_selector ".schedule-timetable-rail[aria-label='Room B timetable'] .timetable-slot-title", text: "Designing resilient systems for distributed teams and reliable services"
    assert_timetable_titles_are_readable
    assert_expanded_short_titles
    assert page.evaluate_script("(() => { const slots = Array.from(document.querySelectorAll(\".schedule-timetable-rail[aria-label='Room B timetable'] .timetable-slot\")); return slots.every((slot, index) => index === 0 || slots[index - 1].getBoundingClientRect().bottom <= slot.getBoundingClientRect().top) })()")
    assert_operator page.evaluate_script("document.documentElement.scrollWidth"), :<=, page.evaluate_script("window.innerWidth")
    page.execute_script("document.querySelector('.schedule-timetable-scroll').scrollLeft = 0; document.querySelector('.schedule-timetable').scrollIntoView({ block: 'start' })")
    save_screenshot(File.join(ENV.fetch("SCHEDULE_SCREENSHOT_DIR"), "schedule-mobile.png")) if ENV["SCHEDULE_SCREENSHOT_DIR"]
    page.execute_script("(() => { const scroll = document.querySelector('.schedule-timetable-scroll'); scroll.scrollLeft = scroll.scrollWidth; })()")
    assert page.evaluate_script("(() => { const scroll = document.querySelector('.schedule-timetable-scroll'); const room = document.querySelector(\".schedule-timetable-rail[aria-label='Room B timetable']\").getBoundingClientRect(); const viewport = scroll.getBoundingClientRect(); return scroll.scrollWidth > scroll.clientWidth && room.left < viewport.right && room.right > viewport.left })()")
    save_screenshot(File.join(ENV.fetch("SCHEDULE_SCREENSHOT_DIR"), "schedule-mobile-room-b.png")) if ENV["SCHEDULE_SCREENSHOT_DIR"]
    assert_schedule_copy_menu
  end

  test "legacy timing can receive a title-only edit in the organizer form" do
    legacy = @rail.schedule_slots.build(
      content: "Legacy agenda item",
      duration_minutes: 3,
      buffer_before_minutes: 1,
      buffer_after_minutes: 3,
      starts_at: @rail.starts_at,
      position: 99
    )
    legacy.save!(validate: false)
    normal = @second_rail.schedule_slots.last

    visit edit_organizer_schedule_rail_schedule_slot_path(@rail, legacy)
    assert_equal "1", find_field("Duration minutes")["min"]
    assert_equal "1", find_field("Duration minutes")["step"]
    assert_equal "1", find_field("Gap before (minutes)")["step"]
    assert_equal "1", find_field("Gap after (minutes)")["step"]
    fill_in "Agenda text", with: "Legacy title changed in Chrome"
    click_button "Update agenda item"
    assert_text "Agenda item updated and times recalculated."
    assert_equal [ "Legacy title changed in Chrome", 3, 1, 3 ], [ legacy.reload.content, legacy.duration_minutes, legacy.buffer_before_minutes, legacy.buffer_after_minutes ]

    visit edit_organizer_schedule_rail_schedule_slot_path(@second_rail, normal)
    assert_equal "5", find_field("Duration minutes")["min"]
    assert_equal "5", find_field("Duration minutes")["step"]
    assert_equal "5", find_field("Gap before (minutes)")["step"]
    assert_equal "5", find_field("Gap after (minutes)")["step"]
  end

  test "accepted agenda selection works on desktop and mobile" do
    linked = @second_rail.schedule_slots.first
    original_talk = linked.proposal
    original_talk.update_column(:title, "Systems")
    @second_rail.recalculate!
    profile = linked.proposal.speaker_profile
    format = linked.proposal.session_format
    available = @conference.proposals.create!(speaker_profile: profile, session_format: format, title: "Building reliable teams")
    available.update_columns(status: "submitted", decision: "accepted")
    pending = @conference.proposals.create!(speaker_profile: profile, session_format: format, title: "Undecided talk")
    pending.update_columns(status: "submitted")
    [ [ 1440, 1000, "desktop" ], [ 390, 844, "mobile" ] ].each do |width, height, name|
      linked.reload
      set_viewport(width, height)
      visit edit_organizer_schedule_rail_schedule_slot_path(@second_rail, linked)
      option_labels = find_field("Accepted talk (optional)").all("option").map(&:text)
      assert_equal "Standalone agenda item", option_labels.first
      assert_equal "Building reliable teams (5 min)", option_labels[1]
      assert_match /Assigned here/, option_labels.last
      assert_no_text "Undecided talk"
      assert_equal linked.proposal_id.to_s, find_field("Accepted talk (optional)").value
      assert_operator page.evaluate_script("document.documentElement.scrollWidth"), :<=, width
      if ENV["SCHEDULE_SCREENSHOT_DIR"]
        save_screenshot(File.join(ENV.fetch("SCHEDULE_SCREENSHOT_DIR"), "accepted-agenda-#{name}.png"))
      end
      select "Building reliable teams (5 min)", from: "Accepted talk (optional)"
      click_button "Update agenda item"
      assert_text "Agenda item updated and times recalculated."
      assert_equal available.id, linked.reload.proposal_id
      @second_rail.update_slot(linked, proposal: original_talk)
    end
  end

  private

  def set_viewport(width, height)
    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: width, height: height, deviceScaleFactor: 1, mobile: width < 760)
    assert_equal width, page.evaluate_script("window.innerWidth")
  end

  def assert_timetable_titles_are_readable
    result = page.evaluate_script(<<~JS)
      (() => {
        const visibleAndContained = (element, container) => {
          const style = window.getComputedStyle(element)
          const box = element.getBoundingClientRect()
          const containerBox = container.getBoundingClientRect()
          return style.display !== "none" && style.visibility !== "hidden" && Number.parseFloat(style.opacity) > 0 &&
            box.width > 0 && box.height > 0 && box.top >= containerBox.top && box.bottom <= containerBox.bottom && box.left >= containerBox.left && box.right <= containerBox.right
        }

        const timetableTitles = [ "Registration and attendee check-in desk", "Opening and community welcome", "Designing resilient systems for distributed teams and reliable services", "A long custom five minute title must fit in this compact direct timetable block", "Five minute question", "Five minute reset", "Ten minute workshop" ]
        const titleChecks = timetableTitles.map((title) => {
          const element = Array.from(document.querySelectorAll(".timetable-slot-title")).find((candidate) => candidate.textContent === title)
          return element && visibleAndContained(element, element.closest(".timetable-slot")) && element.scrollHeight <= element.clientHeight && Number.parseFloat(window.getComputedStyle(element).fontSize) >= 14
        })

        const railGeometry = [ "Day 1", "Room B" ].map((name) => {
          const rail = document.querySelector(`.schedule-timetable-rail[aria-label="${name} timetable"]`)
          const slots = Array.from(rail.querySelectorAll(".timetable-slot"))
          const railBox = rail.getBoundingClientRect()
          return slots.every((slot) => {
            const box = slot.getBoundingClientRect()
            return Math.abs(box.top - railBox.top - Number(slot.dataset.startMinute) * 4) <= 1 && Math.abs(box.height - Number(slot.dataset.durationMinutes) * 4) <= 1
          })
        })
        const dayRail = document.querySelector(".schedule-timetable-rail[aria-label='Day 1 timetable']").getBoundingClientRect()
        const roomRail = document.querySelector(".schedule-timetable-rail[aria-label='Room B timetable']").getBoundingClientRect()
        const twoColumnLayout = dayRail.left < roomRail.left && Math.abs(dayRail.width - roomRail.width) <= 1

        return {
          pass: titleChecks.every(Boolean) && railGeometry.every(Boolean) && twoColumnLayout,
          titleChecks,
          railGeometry,
          twoColumnLayout
        }
      })()
    JS
    assert result.fetch("pass"), result.inspect
  end

  def assert_expanded_short_titles
    [ "Designing resilient systems for distributed teams and reliable services", "A long custom five minute title must fit in this compact direct timetable block" ].each do |title|
      summary = find(".timetable-slot-title", text: title)
      summary.scroll_to(:center)
      page.execute_script("document.querySelector('.schedule-timetable-scroll').scrollLeft = document.querySelector('.schedule-timetable-scroll').scrollWidth")
      title.start_with?("Designing") ? summary.send_keys(:enter) : summary.click
      within(summary.find(:xpath, "..")) do
        assert_selector ".timetable-slot-detail", text: title
        assert_link "Edit agenda item"
        assert page.evaluate_script("(() => { const detail = document.querySelector('.timetable-slot-details[open] .timetable-slot-detail'); const rail = detail.closest('.schedule-timetable-rail').getBoundingClientRect(); const box = detail.getBoundingClientRect(); return detail.scrollWidth <= detail.clientWidth && box.width <= rail.width && box.right <= detail.closest('.schedule-timetable-scroll').getBoundingClientRect().right && parseFloat(getComputedStyle(detail).fontSize) >= 14 })()")
      end
      save_screenshot(File.join(ENV.fetch("SCHEDULE_SCREENSHOT_DIR"), "schedule-expanded-#{page.evaluate_script("window.innerWidth")}.png")) if ENV["SCHEDULE_SCREENSHOT_DIR"]
      summary.send_keys(:enter)
    end
    assert_timetable_titles_are_readable
  end

  def assert_schedule_copy_menu
    page.execute_script("Object.defineProperty(navigator, 'clipboard', { configurable: true, value: { writeText: async (text) => { window.copiedSchedule = text } } })")
    trigger = find("[data-schedule-copy-target='trigger']")
    trigger.send_keys(:arrow_down)
    assert_selector "[role='menu']:not([hidden])"
    assert page.evaluate_script("document.activeElement.getAttribute('role') === 'menuitem'")
    find("[role='menuitem']", text: "Copy as list view").click
    assert_text "Copied to clipboard"
    assert_equal trigger, page.active_element
    copied_list = page.evaluate_script("window.copiedSchedule")
    assert_includes copied_list, "2026-11-21 schedule (Asia/Jakarta)"
    assert_includes copied_list, "Room B"
    assert_includes copied_list, "08:05–08:10 | 5 min | A long custom five minute title must fit in this compact direct timetable block | 5 min after"

    trigger.click
    find("[role='menuitem']", text: "Copy as JSON").click
    assert_equal trigger, page.active_element
    copied_json = JSON.parse(page.evaluate_script("window.copiedSchedule"))
    assert_equal "Asia/Jakarta", copied_json.fetch("timezone")
    assert_equal [ "Day 1", "Room B" ], copied_json.fetch("rails").map { |rail| rail.fetch("name") }
    assert_equal "Timetable Speaker", copied_json.fetch("rails").last.fetch("slots").first.fetch("speaker")
    assert_equal "Talk", copied_json.fetch("rails").last.fetch("slots").first.fetch("session_format")
    assert_equal "Ten minute workshop", copied_json.fetch("rails").last.fetch("slots").last.fetch("title")
    assert_equal 10, copied_json.fetch("rails").last.fetch("slots").last.fetch("duration_minutes")

    page.execute_script("Object.defineProperty(navigator, 'clipboard', { configurable: true, value: { writeText: async () => { throw new Error('blocked') } } }); document.execCommand = () => false")
    trigger.click
    find("[role='menuitem']", text: "Copy as list view").click
    assert_text "Copy failed. Select the schedule and copy it manually."
    assert_equal trigger, page.active_element
  end
end
