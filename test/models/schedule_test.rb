require "test_helper"

class ScheduleTest < ActiveSupport::TestCase
  setup do
    Conference.destroy_all
    @conference = Conference.create!(name: "IDSW 2026", slug: "idsw-2026", timezone: "Asia/Jakarta")
    @format = @conference.session_formats.create!(name: "Regular talk", default_duration_minutes: 30)
    @track = @conference.tracks.create!(name: "Architecture")
    @level = @conference.audience_levels.create!(name: "Intermediate")
    @speaker = User.create!(email: "speaker@example.com")
    @profile = @speaker.create_speaker_profile!(name: "Speaker", bio: "Bio", location: "Jakarta")
  end

  test "Day 1 buffers produce the exact 08:00 to 16:30 agenda" do
    zone = ActiveSupport::TimeZone[@conference.timezone]
    rail = @conference.schedule_rails.create!(content: "Day 1", starts_at: zone.parse("2026-11-21 08:00"))
    items = [
      [ "Registration", 90, 0 ],
      [ "Opening", 30, 0 ],
      [ "Sponsor Talk", 20, 5 ],
      [ "Keynote Talk 1", 45, 5 ],
      [ "Regular Talk 1", 30, 0 ],
      [ "Lunch Break", 60, 0 ],
      [ "Regular Talk 2", 30, 5 ],
      [ "Regular Talk 3", 30, 0 ],
      [ "Coffee Break", 15, 0 ],
      [ "Regular Talk 4", 30, 5 ],
      [ "Keynote Talk 2", 45, 5 ],
      [ "Discussion Panel", 60, 0 ]
    ]
    items.each do |content, duration, buffer_after|
      rail.add_slot(content: content, duration_minutes: duration, buffer_after_minutes: buffer_after)
    end

    rail.recalculate!

    expected = [
      "08:00 - 09:30 Registration",
      "09:30 - 10:00 Opening",
      "10:00 - 10:20 Sponsor Talk",
      "10:25 - 11:10 Keynote Talk 1",
      "11:15 - 11:45 Regular Talk 1",
      "11:45 - 12:45 Lunch Break",
      "12:45 - 13:15 Regular Talk 2",
      "13:20 - 13:50 Regular Talk 3",
      "13:50 - 14:05 Coffee Break",
      "14:05 - 14:35 Regular Talk 4",
      "14:40 - 15:25 Keynote Talk 2",
      "15:30 - 16:30 Discussion Panel"
    ]
    actual = rail.schedule_slots.reload.map do |slot|
      "#{slot.starts_at.in_time_zone(zone).strftime('%H:%M')} - #{slot.ends_at.in_time_zone(zone).strftime('%H:%M')} #{slot.content}"
    end

    assert_equal expected, actual
  end

  test "an accepted reviewed talk supplies title and format duration" do
    proposal = reviewed_proposal(title: "A practical systems talk")
    rail = @conference.schedule_rails.create!(content: "Day 1", starts_at: Time.current.change(min: 0))

    slot = rail.add_slot(
      proposal: proposal,
      content: "Ignored text",
      duration_minutes: 999
    )

    assert_equal "A practical systems talk", slot.content
    assert_equal 30, slot.duration_minutes
    assert_includes @conference.proposals.reviewed, proposal
  end

  test "an undecided talk cannot be linked" do
    proposal = @conference.proposals.create!(speaker_profile: @profile, title: "Not reviewed", session_format: @format)
    rail = @conference.schedule_rails.create!(content: "Day 1", starts_at: Time.current.change(min: 0))
    slot = rail.schedule_slots.build(proposal: proposal, content: "Ignored", duration_minutes: 30, starts_at: rail.starts_at)

    assert_not slot.valid?
    assert_includes slot.errors[:proposal], "must be an accepted submitted talk"
  end

  test "later talk and format edits refresh every linked rail and downstream time" do
    zone = ActiveSupport::TimeZone[@conference.timezone]
    proposal = reviewed_proposal(title: "Original title")
    first_rail = @conference.schedule_rails.create!(content: "Day 1", starts_at: zone.parse("2026-11-21 08:00"))
    second_rail = @conference.schedule_rails.create!(content: "Day 2", starts_at: zone.parse("2026-11-22 09:00"))

    first_link = first_rail.add_slot(proposal: proposal, content: "Ignored", duration_minutes: 1)
    standalone = first_rail.add_slot(content: "Coffee Break", duration_minutes: 15, buffer_before_minutes: 5)
    second_link_on_same_rail = first_rail.add_slot(proposal: proposal, content: "Ignored again", duration_minutes: 1)
    second_rail_link = second_rail.add_slot(proposal: proposal, content: "Ignored", duration_minutes: 1)
    second_rail_standalone = second_rail.add_slot(content: "Closing", duration_minutes: 20)

    proposal.update!(title: "Current title")
    @format.update!(default_duration_minutes: 45)

    assert_equal [ "Current title", "Current title", "Current title" ], [ first_link.reload.content, second_link_on_same_rail.reload.content, second_rail_link.reload.content ]
    assert_equal [ 45, 45, 45 ], [ first_link.duration_minutes, second_link_on_same_rail.duration_minutes, second_rail_link.duration_minutes ]
    assert_equal zone.parse("2026-11-21 08:50"), standalone.reload.starts_at
    assert_equal zone.parse("2026-11-21 09:05"), second_link_on_same_rail.starts_at
    assert_equal zone.parse("2026-11-22 09:45"), second_rail_standalone.reload.starts_at
    assert_equal "Coffee Break", standalone.content
    assert_equal 15, standalone.duration_minutes
  end

  test "slot mutation rolls back when recalculation fails" do
    rail = @conference.schedule_rails.create!(content: "Day 1", starts_at: Time.current.change(min: 0))
    first = rail.add_slot(content: "Opening", duration_minutes: 30)
    second = rail.add_slot(content: "Talk", duration_minutes: 30)
    assert_equal [ 0, 1 ], [ first.position, second.position ]

    rail.define_singleton_method(:recalculate_locked!) { raise "forced recalculation failure" }
    assert_raises(RuntimeError) { rail.update_slot(first, content: "Changed", duration_minutes: 45) }

    assert_equal "Opening", first.reload.content
    assert_equal 30, first.duration_minutes
    assert_equal second.starts_at, first.ends_at
  end

  test "legacy short slots remain editable and reorderable until timing changes" do
    rail = @conference.schedule_rails.create!(content: "Day 1", starts_at: Time.zone.parse("2026-11-21 08:00"))
    legacy = rail.schedule_slots.build(content: "Legacy one", duration_minutes: 1, starts_at: rail.starts_at, position: 0)
    legacy.save!(validate: false)
    later = rail.schedule_slots.build(content: "Legacy three", duration_minutes: 3, starts_at: rail.starts_at + 1.minute, position: 1)
    later.save!(validate: false)

    assert rail.update_slot(legacy, content: "Edited legacy").persisted?
    assert rail.move_slot!(legacy.reload, 1)
    assert_equal [ 3, 1 ], rail.schedule_slots.reload.pluck(:duration_minutes)
    assert_not rail.update_slot(legacy.reload, duration_minutes: 5).errors.any?
    assert_equal 5, legacy.reload.duration_minutes
  end

  test "new rails reject seconds outside five-minute boundaries" do
    rail = @conference.schedule_rails.build(content: "Seconds", starts_at: Time.zone.parse("2026-11-21 08:05:30"))

    assert_not rail.valid?
    assert_includes rail.errors[:starts_at], "must use a five-minute step"
  end

  test "invalid linked format timing rolls back before changing a rail" do
    format = @conference.session_formats.create!(name: "Five", default_duration_minutes: 5)
    proposal = reviewed_proposal(title: "Five minute linked", format: format)
    rail = @conference.schedule_rails.create!(content: "Day 1", starts_at: Time.zone.parse("2026-11-21 08:00"))
    linked = rail.add_slot(proposal: proposal, content: "Ignored", duration_minutes: 5)
    follower = rail.add_slot(content: "Follower", duration_minutes: 5)
    starts_at = follower.starts_at

    assert_raises(ActiveRecord::RecordInvalid) { format.update!(default_duration_minutes: 7) }
    assert_equal 5, format.reload.default_duration_minutes
    assert_equal [ 5, starts_at ], [ linked.reload.duration_minutes, follower.reload.starts_at ]
  end

  test "a review cannot substitute for acceptance and eligibility is checked again on save" do
    talk = reviewed_proposal(title: "Reviewed but undecided")
    talk.update_columns(decision: "pending")
    rail = @conference.schedule_rails.create!(content: "Day 1", starts_at: Time.current.change(min: 0))
    assert_not rail.add_slot(proposal: talk).persisted?
    talk.update_columns(decision: "accepted")
    slot = rail.schedule_slots.build(proposal: talk, position: 0, starts_at: rail.starts_at)
    assert slot.valid?
    talk.update_columns(decision: "rejected")
    assert_not slot.save
    assert_includes slot.errors[:proposal], "must be an accepted submitted talk"
  end

  test "a withdrawn accepted talk cannot be newly linked and a stale link permits recalculation" do
    talk = reviewed_proposal(title: "Accepted")
    rail = @conference.schedule_rails.create!(content: "Day 1", starts_at: Time.current.change(min: 0))
    linked = rail.add_slot(proposal: talk)
    talk.update_columns(status: "withdrawn")
    assert_not rail.add_slot(proposal: talk).persisted?
    rail.recalculate!
    assert_equal talk.id, linked.reload.proposal_id
    assert rail.update_slot(linked, buffer_after_minutes: 5).errors.empty?
  end

  private

  def reviewed_proposal(title:, format: @format)
    proposal = @conference.proposals.create!(
      speaker_profile: @profile,
      title: title,
      abstract: "A complete abstract.",
      excerpt_summary: "A complete summary.",
      audience: "Software engineers",
      key_takeaways: "Practical lessons",
      session_format: format,
      track: @track,
      audience_level: @level
    )
    proposal.update_columns(status: "submitted", decision: "accepted", submitted_at: Time.current)
    rubric = @conference.rubrics.build(name: "Program")
    rubric.rubric_criteria.build(name: "Clarity")
    rubric.rubric_levels.build(label: "Strong", score: 4)
    rubric.rubric_levels.build(label: "Weak", score: 1)
    rubric.save!
    reviewer = User.create!(email: "reviewer@example.com")
    reviewer.ensure_role!(:reviewer, @conference)
    assignment = @conference.reviewer_assignments.find_by!(proposal: proposal, reviewer: reviewer, rubric: rubric)
    review = assignment.create_review!
    review.update_column(:status, "submitted")
    proposal
  end
end
