require "application_system_test_case"

class ResponsiveHomepageTest < ApplicationSystemTestCase
  setup do
    Conference.destroy_all
    @conference = Conference.create!(
      name: "Indonesia Software Conference 2026",
      slug: "idsw-2026",
      timezone: "Asia/Jakarta"
    )
    @conference.create_cfp_setting!(
      public_title: "Developer Conference",
      public_intro: "Submit a practical talk.",
      blind_review_enabled: true,
      opens_at: 1.day.ago,
      closes_at: 1.month.from_now,
      published_at: Time.current
    )
  end

  test "mobile homepage uses a burger menu and full-width section calls to action" do
    page.current_window.resize_to(390, 844)
    visit public_cfp_path(@conference.slug)

    assert_selector ".nav-menu > summary", visible: :visible
    assert_no_selector ".app-nav", visible: :visible

    find(".nav-menu > summary").click

    assert_selector ".app-nav", visible: :visible
    submit_buttons = all(".home-section-cta .button", text: /submit proposal/i)
    assert_equal 3, submit_buttons.size
    submit_buttons.each do |button|
      button_width = button.evaluate_script("this.getBoundingClientRect().width")
      container_width = button.evaluate_script("this.parentElement.getBoundingClientRect().width")
      assert_in_delta container_width, button_width, 0.5
      assert_equal "uppercase", button.evaluate_script("getComputedStyle(this).textTransform")
    end
  end

  test "desktop navigation remains expanded" do
    page.current_window.resize_to(1400, 900)
    visit public_cfp_path(@conference.slug)

    assert_no_selector ".nav-menu > summary", visible: :visible
    assert_selector ".app-nav", visible: :visible
    click_link "Sign in", match: :first

    assert_current_path new_session_path
  end

  test "submitted proposal counter is visible at desktop and mobile widths" do
    profile = User.create!(email: "counter-speaker@example.com").create_speaker_profile!(name: "Counter Speaker")
    2.times do |index|
      proposal = @conference.proposals.create!(speaker_profile: profile, title: "Submitted #{index}")
      proposal.update_columns(status: "submitted", submitted_at: Time.current)
    end
    @conference.proposals.create!(speaker_profile: profile, title: "Draft")

    [ [ 1400, 900 ], [ 390, 844 ] ].each do |width, height|
      page.current_window.resize_to(width, height)
      visit public_cfp_path(@conference.slug)

      assert_selector ".submission-count", text: "2 proposals submitted", visible: :visible
    end
  end

  test "proposal lists retain panel padding and preview panels have space between them" do
    user = User.create!(email: "layout-speaker@example.com")
    profile = user.create_speaker_profile!(name: "Layout Speaker")
    proposal = @conference.proposals.create!(speaker_profile: profile, title: "Layout proposal")
    raw_token, = LoginToken.issue!(email: user.email, ip: "127.0.0.1", user_agent: "system test")
    visit magic_link_path(raw_token)

    visit speaker_dashboard_path
    proposal_row = find(".proposal-list-row")

    assert_equal "22px", proposal_row.evaluate_script("getComputedStyle(this).paddingLeft")
    assert_equal "22px", proposal_row.evaluate_script("getComputedStyle(this).paddingRight")
    assert_equal "1px", proposal_row.evaluate_script("getComputedStyle(this).borderBottomWidth")

    visit preview_speaker_proposal_path(proposal)
    preview_groups = all(".proposal-preview-panels > *")

    assert_equal 3, preview_groups.size
    first_gap = preview_groups[1].evaluate_script("this.getBoundingClientRect().top") - preview_groups[0].evaluate_script("this.getBoundingClientRect().bottom")
    second_gap = preview_groups[2].evaluate_script("this.getBoundingClientRect().top") - preview_groups[1].evaluate_script("this.getBoundingClientRect().bottom")
    assert_in_delta 18, first_gap, 0.5
    assert_in_delta 18, second_gap, 0.5
  end

  test "dynamically added supporting links survive saving, reloading, and previewing" do
    user = User.create!(email: "multiple-links-system@example.com")
    profile = user.create_speaker_profile!(name: "Multiple Links")
    proposal = @conference.proposals.create!(speaker_profile: profile, title: "Multiple links")
    raw_token, = LoginToken.issue!(email: user.email, ip: "127.0.0.1", user_agent: "system test")
    visit magic_link_path(raw_token)

    visit edit_speaker_proposal_path(proposal)
    within("section.panel", text: "Supporting links") do
      click_button "Add link"
      click_button "Add link"

      assert_selector ".nested-row", count: 2
      all("input[type='url']").then do |inputs|
        inputs[0].set("https://example.com/first")
        inputs[1].set("https://example.com/second")
      end
      all("input[name$='[label]']").then do |inputs|
        inputs[0].set("First reference")
        inputs[1].set("Second reference")
      end
    end

    click_button "Save draft"
    assert_current_path edit_speaker_proposal_path(proposal)
    assert_selector "input[value='https://example.com/first']"
    assert_selector "input[value='https://example.com/second']"

    visit preview_speaker_proposal_path(proposal)
    assert_link "First reference", href: "https://example.com/first"
    assert_link "Second reference", href: "https://example.com/second"
  end

  test "proposal lifecycle presents a retraction gate and under-review lock" do
    user = User.create!(email: "lifecycle-system@example.com")
    profile = user.create_speaker_profile!(name: "Lifecycle Speaker")
    proposal = @conference.proposals.create!(speaker_profile: profile, title: "Lifecycle proposal")
    raw_token, = LoginToken.issue!(email: user.email, ip: "127.0.0.1", user_agent: "system test")
    visit magic_link_path(raw_token)

    visit preview_speaker_proposal_path(proposal)
    assert_text "After you submit, use Retract to Edit"
    assert_button "Submit proposal"
    assert_selector "button[data-turbo-confirm*='Retract to Edit']"

    proposal.update_columns(status: "submitted", submitted_at: Time.current)
    visit preview_speaker_proposal_path(proposal)
    assert_button "Retract to Edit"
    assert_no_link "Back to edit"

    accept_confirm { click_button "Retract to Edit" }
    assert_current_path edit_speaker_proposal_path(proposal)
    assert_text "Submission cancelled. Your proposal is now a draft."

    proposal.update_columns(status: "submitted", submitted_at: Time.current)
    reviewer = User.create!(email: "lifecycle-reviewer@example.com")
    reviewer.ensure_role!(:reviewer, @conference)
    rubric = @conference.rubrics.build(name: "Lifecycle rubric")
    rubric.rubric_criteria.build(name: "Clarity", position: 0)
    rubric.rubric_levels.build(label: "Strong", score: 4, position: 0)
    rubric.rubric_levels.build(label: "Weak", score: 1, position: 1)
    rubric.save!
    @conference.reviewer_assignments.find_by!(proposal: proposal, reviewer: reviewer, rubric: rubric).start!

    visit preview_speaker_proposal_path(proposal)
    assert_text "under review and can no longer be retracted or edited"
    assert_no_button "Retract to Edit"
    assert_no_link "Back to edit"
  end
end
