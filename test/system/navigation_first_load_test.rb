require "application_system_test_case"

# Return at DOMContentLoaded so a dynamic controller import can remain pending.
Capybara.register_driver :navigation_chrome do |app|
  options = Selenium::WebDriver::Chrome::Options.new
  options.binary = ENV["IDSW_TEST_CHROME_BINARY"] if ENV["IDSW_TEST_CHROME_BINARY"].present?
  options.add_argument("--headless=new")
  options.add_argument("--window-size=1400,1000")
  options.page_load_strategy = :eager
  Capybara::Selenium::Driver.new(app, browser: :chrome, options: options)
end

class NavigationFirstLoadTest < ApplicationSystemTestCase
  driven_by :navigation_chrome

  setup do
    Conference.destroy_all
    @conference = Conference.create!(name: "Navigation QA", slug: "navigation-qa", timezone: "Asia/Jakarta")
    @conference.create_cfp_setting!(public_intro: "Synthetic navigation test conference.")
    @user = User.create!(email: "navigation-qa@example.com")
    @user.create_speaker_profile!(name: "Navigation QA")
    @user.ensure_role!(:organizer, @conference)
    @original_app = Capybara.app
    @navigation_release = Concurrent::Event.new
    @navigation_requested = Concurrent::Event.new
    Capybara.app = ->(env) do
      if @delay_navigation && env["PATH_INFO"].include?("responsive_navigation_controller")
        @navigation_requested.set
        @navigation_release.wait(30)
      end
      @original_app.call(env)
    end
    Capybara.reset_sessions!
  end

  teardown do
    @delay_navigation = false
    @navigation_release.set
    Capybara.reset_sessions!
    Capybara.app = @original_app
  end

  test "first desktop document works while the responsive controller is still loading" do
    @delay_navigation = true
    first_visit(width: 1400)
    assert_navigation_pending

    assert_no_selector ".app-nav .nav-group[open]"
    assert_selector ".nav-group > summary", count: 3
    save_navigation_screenshot("desktop-closed")
    yours = find(".nav-group > summary", text: /yours/i)
    yours.click
    assert_link "Your Proposals"
    assert_link_receives_pointer("Your Proposals")
    save_navigation_screenshot("desktop-first-load")

    release_navigation
    wait_for_navigation
    assert_selector ".nav-group[open]", text: /yours/i
    yours.send_keys(:escape)
    assert_no_selector ".nav-group[open]"
    assert_equal yours, page.find(":focus")

    yours.send_keys(:enter)
    assert_link "Your Proposals"
    click_outside_navigation
    assert_no_selector ".nav-group[open]"
    find(".nav-group > summary", text: /yours/i).click
    click_link "Your Proposals"
    assert_current_path speaker_dashboard_path
  end

  test "first mobile document supports touch before the responsive controller loads" do
    @delay_navigation = true
    first_visit(width: 390)
    assert_navigation_pending

    assert_no_selector ".app-nav"
    save_navigation_screenshot("mobile-closed")
    toggle = find(".nav-menu > summary")
    browser.execute_cdp("Emulation.setTouchEmulationEnabled", enabled: true)
    bounds = toggle.evaluate_script("this.getBoundingClientRect().toJSON()")
    point = { x: bounds["x"] + bounds["width"] / 2, y: bounds["y"] + bounds["height"] / 2 }
    browser.execute_cdp("Input.dispatchTouchEvent", type: "touchStart", touchPoints: [ point ])
    browser.execute_cdp("Input.dispatchTouchEvent", type: "touchEnd", touchPoints: [])
    assert_selector ".nav-group-label", count: 3
    assert_link_receives_pointer("Your Proposals")
    save_navigation_screenshot("mobile-first-load")

    release_navigation
    wait_for_navigation
    assert_selector ".nav-menu[open]"
    toggle.send_keys(:escape)
    assert_no_selector ".app-nav"
    assert_equal toggle, page.find(":focus")
    toggle.send_keys(:space)
    assert_link "Your Proposals"
    click_outside_navigation
    assert_no_selector ".app-nav"
    find(".nav-menu > summary").click
    click_link "Your Proposals"
    assert_current_path speaker_dashboard_path
  end

  test "a first login redirect and a refresh work at both viewport sizes" do
    [ 1400, 390 ].each do |width|
      Capybara.reset_sessions!
      first_visit(width: width, login_redirect: true)
      wait_for_navigation
      assert_menus_start_closed(width)
      open_yours(width)
      assert_link_receives_pointer("Your Proposals")
      page.refresh
      wait_for_navigation
      assert_menus_start_closed(width)
      open_yours(width)
      click_link "Your Proposals"
      assert_current_path speaker_dashboard_path
      assert_empty browser.logs.get(:browser).select { |log| log.level == "SEVERE" }
    end
  end

  test "Turbo visits back navigation and resize reset menus without another document load" do
    first_visit(width: 1400)
    wait_for_navigation
    page.execute_script("window.navigationDocument = 'original'")
    open_yours(1400)
    click_link "CFP", exact: true
    assert_current_path public_cfp_path(@conference.slug)
    wait_for_navigation
    assert_equal "original", page.evaluate_script("window.navigationDocument")
    assert_menus_start_closed(1400)
    open_yours(1400)
    page.go_back
    assert_current_path speaker_dashboard_path
    wait_for_navigation
    assert_equal "original", page.evaluate_script("window.navigationDocument")
    assert_menus_start_closed(1400)

    open_yours(1400)
    resize_viewport(390)
    assert_menus_start_closed(390)
    open_yours(390)
    resize_viewport(1400)
    assert_menus_start_closed(1400)
    open_yours(1400)
    assert_link_receives_pointer("Your Proposals")
  end

  test "native menus and links work with JavaScript disabled" do
    [ 1400, 390 ].each do |width|
      Capybara.reset_sessions!
      first_visit(width: width, javascript: false)
      assert_menus_start_closed(width)
      open_yours(width)
      assert_link_receives_pointer("Your Proposals")
      click_link "Your Proposals"
      assert_current_path speaker_dashboard_path
      assert_menus_start_closed(width)
    end
  end

  private

  def browser
    page.driver.browser
  end

  def first_visit(width:, login_redirect: false, javascript: true)
    login = ActionDispatch::Integration::Session.new(Rails.application)
    raw_token, = LoginToken.issue!(email: @user.email, ip: "127.0.0.1", user_agent: "system test")
    unless login_redirect
      login.get magic_link_path(raw_token)
      UserSession.last.elevate!
      browser.execute_cdp("Network.setCookie", name: "idsw_session_id", value: login.cookies["idsw_session_id"], url: page.server.base_url)
    end
    browser.execute_cdp("Network.enable")
    browser.execute_cdp("Network.setCacheDisabled", cacheDisabled: true)
    browser.execute_cdp("Emulation.setScriptExecutionDisabled", value: !javascript)
    resize_viewport(width)
    visit(login_redirect ? magic_link_path(raw_token) : speaker_dashboard_path)
    assert_current_path speaker_dashboard_path
    assert_equal width, page.evaluate_script("window.innerWidth")
  end

  def resize_viewport(width)
    page.current_window.resize_to(width, 1000)
    browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: width, height: width < 820 ? 844 : 1000, deviceScaleFactor: 1, mobile: width < 820)
  end

  def assert_navigation_pending
    assert @navigation_requested.wait(5), "The responsive module request must be held"
    assert_not page.evaluate_script("window.Stimulus?.controllers.some(controller => controller.identifier === 'responsive-navigation')")
  end

  def release_navigation
    @delay_navigation = false
    assert @navigation_requested.wait(5), "The responsive module request must be held"
    @navigation_release.set
  end

  def wait_for_navigation
    assert_selector ".app-header" do
      page.evaluate_script("window.Stimulus?.controllers.some(controller => controller.identifier === 'responsive-navigation')")
    end
  end

  def assert_menus_start_closed(width)
    if width < 820
      assert_no_selector ".app-nav"
      assert_selector ".nav-menu:not([open])"
    else
      assert_selector ".app-nav"
      assert_no_selector ".nav-group[open]"
    end
  end

  def open_yours(width)
    if width < 820
      find(".nav-menu > summary").click
    else
      find(".nav-group > summary", text: /yours/i).click
    end
    assert_link "Your Proposals"
  end

  def click_outside_navigation
    browser.execute_cdp("Input.dispatchMouseEvent", type: "mousePressed", x: 2, y: 2, button: "left", clickCount: 1)
    browser.execute_cdp("Input.dispatchMouseEvent", type: "mouseReleased", x: 2, y: 2, button: "left", clickCount: 1)
  end

  def assert_link_receives_pointer(text)
    link = find_link(text)
    assert link.evaluate_script(<<~JS), "#{text} must receive a pointer click"
      (() => {
        const bounds = this.getBoundingClientRect()
        return this.contains(document.elementFromPoint(bounds.x + bounds.width / 2, bounds.y + bounds.height / 2))
      })()
    JS
  end

  def save_navigation_screenshot(name)
    return unless ENV["NAVIGATION_SCREENSHOT_DIR"]

    save_screenshot(File.join(ENV.fetch("NAVIGATION_SCREENSHOT_DIR"), "#{name}.png"))
  end
end
