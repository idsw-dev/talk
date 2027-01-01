require "application_system_test_case"

class SpeakerCommunicationsBrowserTest < ApplicationSystemTestCase
  setup do
    Conference.destroy_all
    @conference = conference = Conference.create!(name: "Mail QA", slug: "mail-qa", timezone: "Asia/Jakarta")
    organizer = User.create!(email: "mail-qa@example.com")
    organizer.ensure_role!(:organizer, conference)
    raw_token, = LoginToken.issue!(email: organizer.email, ip: "127.0.0.1", user_agent: "system test")
    visit magic_link_path(raw_token)
    UserSession.last.elevate!
  end

  test "create a list and review a Markdown message on a narrow screen" do
    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: 390, height: 844, deviceScaleFactor: 1, mobile: false)
    visit organizer_speaker_mailing_lists_path
    fill_in "List name", with: "Speaker travel"
    click_button "Create recipient list"
    assert_selector "h1", text: "Speaker travel"
    fill_in "Subject", with: "Travel details"
    fill_in "Email body (Markdown)", with: "# Welcome\n\n**Bring your ticket.**"
    click_button "Save list and message"
    assert_text "List and message saved."
    fill_in "recipient_name", with: "Test speaker"
    fill_in "recipient_email", with: "travel-speaker@example.com"
    click_button "Add recipient"
    assert_text "Recipient added."
    assert_text "travel-speaker@example.com"
    assert_selector "form form", count: 0
    click_link "Review email and recipients"
    assert_selector "h1", text: "Review speaker email"
    assert_selector "strong", text: "Bring your ticket."
    assert_text "travel-speaker@example.com"
    assert page.evaluate_script("document.documentElement.scrollWidth <= window.innerWidth"), "Page must fit a narrow screen"
    save_screenshot(File.join(Capybara.save_path, "speaker-communication-review.png"))
    click_button "Confirm and send emails"
    assert_text "Emails queued"
    assert_equal "travel-speaker@example.com", EmailDelivery.last.recipient_email
  ensure
    page.driver.browser.execute_cdp("Emulation.clearDeviceMetricsOverride")
  end

  test "wide screens use columns and small screens stack without overflow" do
    list = @conference.speaker_mailing_lists.create!(name: "Speaker travel", subject: "Arrival details", body: "# Welcome\n\n**Bring your ticket.**")
    list.recipients.create!(name: "A speaker with a long display name " * 4, email: "#{'speaker' * 8}@example.com")
    [ [ 1920, 1080 ], [ 1440, 1000 ], [ 1024, 768 ], [ 768, 1024 ], [ 390, 844 ], [ 320, 700 ] ].each do |width, height|
      page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: width, height: height, deviceScaleFactor: 1, mobile: false)
      visit organizer_speaker_mailing_lists_path
      assert_selector "h1", text: "Speaker Communications"
      assert_page_fits(width)
      assert_panel_layout(".mailing-index-grid > .panel", width)

      visit organizer_speaker_mailing_list_path(list)
      assert_selector "h1", text: "Speaker travel"
      assert_page_fits(width)
      message, criteria = panel_bounds(".mailing-message, .mailing-criteria")
      if width > 980
        assert_operator criteria.fetch("left"), :>=, message.fetch("right"), "Criteria must sit beside the message at #{width}px"
        assert_operator message.fetch("width"), :<=, 880, "Message width must remain readable"
      else
        assert_operator criteria.fetch("top"), :>=, message.fetch("bottom"), "Controls must stack at #{width}px"
      end
      save_screenshot(File.join(Capybara.save_path, "speaker-communications-#{width}.png")) if width.in?([ 1920, 390 ])

      click_link "Review email and recipients"
      assert_selector "h1", text: "Review speaker email"
      find("summary", text: "Plain text copy").click
      assert_page_fits(width)
      assert_panel_layout(".mailing-review-grid > .panel", width)
    end
  ensure
    page.driver.browser.execute_cdp("Emulation.clearDeviceMetricsOverride")
  end

  private

  def assert_page_fits(width)
    assert page.evaluate_script("document.documentElement.scrollWidth <= window.innerWidth"), "Page must fit #{width}px without horizontal scrolling"
  end

  def panel_bounds(selector)
    page.evaluate_script("Array.from(document.querySelectorAll(#{selector.to_json})).map(element => { const rect = element.getBoundingClientRect(); return { left: rect.left, right: rect.right, top: rect.top, bottom: rect.bottom, width: rect.width }; })")
  end

  def assert_panel_layout(selector, width)
    first, second = panel_bounds(selector)
    if width > 980
      assert_operator second.fetch("left"), :>=, first.fetch("right"), "Panels must share a row at #{width}px"
    else
      assert_operator second.fetch("top"), :>=, first.fetch("bottom"), "Panels must stack at #{width}px"
    end
  end
end
