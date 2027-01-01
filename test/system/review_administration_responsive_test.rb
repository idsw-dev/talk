require "application_system_test_case"

class ReviewAdministrationResponsiveTest < ApplicationSystemTestCase
  setup do
    Conference.destroy_all
    @conference = Conference.create!(name: "IDSW Review QA", slug: "idsw-review-qa", timezone: "Asia/Jakarta")
    @conference.create_cfp_setting!(blind_review_enabled: true)
    @conference.email_templates.create!(template_key: "login_link", subject: "Login", body: "%{login_url}")
    @track = @conference.tracks.create!(name: "Architecture")
    @format = @conference.session_formats.create!(name: "Talk", default_duration_minutes: 30)
    @level = @conference.audience_levels.create!(name: "Advanced")
    @rubric = @conference.rubrics.build(name: "Program rubric")
    @rubric.rubric_criteria.build(name: "Clarity", position: 0)
    @rubric.rubric_levels.build(label: "Strong", score: 4, position: 0)
    @rubric.rubric_levels.build(label: "Weak", score: 1, position: 1)
    @rubric.save!
    speaker = User.create!(email: "qa-speaker@example.com")
    profile = speaker.create_speaker_profile!(name: "Private Speaker", bio: "Hidden", location: "Jakarta")
    @proposal = @conference.proposals.create!(
      speaker_profile: profile,
      title: "Designing systems that recover",
      abstract: "Recovery patterns without identity clues.",
      excerpt_summary: "Practical recovery patterns for distributed systems.",
      audience: "Engineers",
      key_takeaways: "Safer recovery design",
      track: @track,
      session_format: @format,
      audience_level: @level,
      status: "submitted",
      submitted_at: Time.current
    )
  end

  test "organizer progress is usable in desktop Chrome" do
    organizer = User.create!(email: "qa-organizer@example.com")
    organizer.ensure_role!(:organizer, @conference)
    sign_in(organizer)
    UserSession.last.elevate!

    page.current_window.resize_to(1440, 1000)
    visit organizer_review_progress_path

    assert_selector ".organizer-only-label", text: /organizer only/i
    assert_selector ".nav-group > summary", text: /yours/i, count: 1
    assert_selector ".nav-group > summary", text: /reviewers/i, count: 1
    assert_selector ".nav-group > summary", text: /organizer/i, count: 1
    %w[Yours Reviewers Organizer].each do |group_name|
      summary = find(".nav-group > summary", text: /#{group_name}/i)
      summary.click
      assert_selector ".nav-group[open]", text: /#{group_name}/i
      save_screenshot(File.join(ENV.fetch("NAVIGATION_SCREENSHOT_DIR"), "desktop-#{group_name.downcase}.png")) if ENV["NAVIGATION_SCREENSHOT_DIR"]
      summary.send_keys(:escape)
      assert_no_selector ".nav-group[open]", text: /#{group_name}/i
    end
    assert_selector ".review-summary-card", count: 1
    assert_text "Designing systems that recover"
    assert_link "Compare submitted reviews"
    assert_operator page.evaluate_script("document.documentElement.scrollWidth"), :<=, page.evaluate_script("window.innerWidth")
  end

  test "reviewer queue and grouped navigation are usable in mobile Chrome" do
    reviewer = User.create!(email: "qa-reviewer@example.com")
    reviewer.ensure_role!(:reviewer, @conference)
    sign_in(reviewer)

    page.current_window.resize_to(390, 844)
    visit reviewer_queue_path

    assert_no_selector ".app-nav", visible: :visible
    find(".nav-menu > summary").click
    assert_selector ".app-nav", visible: :visible
    assert_selector ".nav-group-label", text: /yours/i
    assert_selector ".nav-group-label", text: /reviewers/i
    assert_no_selector ".nav-group-label", text: /organizer/i
    assert_no_selector ".organizer-only-label"
    assert_selector ".review-summary-card", count: 1
    save_screenshot(File.join(ENV.fetch("NAVIGATION_SCREENSHOT_DIR"), "mobile-navigation.png")) if ENV["NAVIGATION_SCREENSHOT_DIR"]
    assert_link "Start review"
    assert_link "Compare submitted reviews"
    assert_no_text "Private Speaker"
    assert_operator page.evaluate_script("document.documentElement.scrollWidth"), :<=, page.evaluate_script("window.innerWidth")
  end

  test "organizer edits a submitted rating without reopening it" do
    organizer = User.create!(email: "qa-review-update@example.com")
    organizer.ensure_role!(:organizer, @conference)
    assignment = @conference.reviewer_assignments.find_by!(proposal: @proposal, reviewer: organizer)
    review = assignment.create_review!(recommendation: "accept", private_notes: "Original note", committee_comments: "Original comment")
    @rubric.rubric_criteria.each { |criterion| review.review_scores.create!(rubric_criterion: criterion, rubric_level: @rubric.rubric_levels.first) }
    review.submit!
    sign_in(organizer)
    UserSession.last.elevate!

    visit reviewer_queue_path
    click_link "Edit submitted rating"
    assert_current_path reviewer_assignment_path(assignment)
    assert_button "Update submitted rating"
    assert_no_button "Save draft"
    assert_no_button "Submit review"
    assert_no_button "Declare conflict"

    select "Reject", from: "Recommendation"
    fill_in "Private notes", with: "Updated private note"
    fill_in "Committee comments", with: "Updated committee comment"
    click_button "Update submitted rating"

    assert_current_path reviewer_queue_path
    assert_text "Submitted rating updated."
    assert_no_text "Reopen the submitted review before editing it."
    assert_no_text "No route matches"
    assert_equal "submitted", assignment.reload.status
    assert_equal "submitted", review.reload.status
  end

  private

  def sign_in(user)
    raw_token, = LoginToken.issue!(email: user.email, ip: "127.0.0.1", user_agent: "system test")
    visit magic_link_path(raw_token)
  end
end
