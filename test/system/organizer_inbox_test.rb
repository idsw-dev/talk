require "application_system_test_case"
require_relative "../support/inbox_test_support"

class OrganizerInboxBrowserTest < ApplicationSystemTestCase
  include InboxTestSupport

  setup do
    setup_inbox_environment
    @saved_csrf = ActionController::Base.allow_forgery_protection
    ActionController::Base.allow_forgery_protection = true
    @conference = make_inbox_conference
    @organizer = User.create!(email: "inbox-browser@example.com")
    @organizer.ensure_role!(:organizer, @conference)
    token, = LoginToken.issue!(email: @organizer.email, ip: "127.0.0.1", user_agent: "Inbox browser test")
    visit magic_link_path(token)
    UserSession.last.elevate!
    @email = incoming_email(@conference, subject: "Speaker arrival and dinner RSVP")
    @email.update!(status: "imported", imported_at: Time.current, text_body: "Hello organizers.\n\nI will arrive on Friday afternoon. Please reserve one place for the speaker dinner.\n\nI have attached my arrival details. Thank you for your help.\n\nReference: " + "RSVP" * 60,
      html_body: "<h2>Arrival details</h2><p><strong>Safe content</strong></p><img src='https://tracker.example.com/pixel'><script>alert(1)</script>")
    @email.attachments.attach(io: StringIO.new("Controlled attachment"), filename: "arrival.pdf", content_type: "application/pdf")
  end

  teardown do
    restore_inbox_environment
    ActionController::Base.allow_forgery_protection = @saved_csrf
    page.driver.browser.execute_cdp("Emulation.clearDeviceMetricsOverride")
  end

  test "desktop and mobile inbox support search safe HTML and personal read controls" do
    [ [ 1920, 1080 ], [ 390, 844 ], [ 320, 700 ] ].each do |width, height|
      page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: width, height: height, deviceScaleFactor: 1, mobile: false)
      visit organizer_incoming_emails_path
      assert_selector "h1", text: "Inbox"
      fill_in "Search sender or subject", with: "arrival"
      click_button "Search"
      assert_text "1 message"
      click_link @email.display_subject
      assert_selector ".inbox-reader h2", text: @email.display_subject
      assert_text "Hello organizers."
      assert_link "arrival.pdf"
      find("summary", text: "HTML view").click
      assert_selector ".inbox-email-body strong", text: "Safe content"
      assert_selector ".inbox-email-body img, .inbox-email-body script", count: 0
      assert page.evaluate_script("document.documentElement.scrollWidth <= window.innerWidth"), "Inbox must fit #{width}px"
      panels = page.evaluate_script("Array.from(document.querySelectorAll('.inbox-layout > section')).map(el => { const r=el.getBoundingClientRect(); return {left:r.left,right:r.right,top:r.top,bottom:r.bottom}; })")
      if width > 980
        assert_operator panels.last.fetch("left"), :>=, panels.first.fetch("right")
      else
        assert_operator panels.last.fetch("top"), :>=, panels.first.fetch("bottom")
      end
      save_inbox_screenshot("organizer-inbox-#{width}.png")
      if @email.read_by?(@organizer)
        click_button "Mark unread"
        assert_text "Email marked as unread."
      else
        click_button "Mark read"
        assert_text "Email marked as read."
      end
    end
  end

  test "push is opt in and device subscription can be enabled then removed" do
    configure_test_vapid
    attributes = push_attributes
    visit edit_organizer_inbox_settings_path
    assert_button "Enable notifications on this device", wait: 5
    page.execute_script(<<~JS, attributes.stringify_keys)
      const attributes = arguments[0]
      window.inboxPermissionRequests = 0
      window.inboxPushSubscription = null
      Object.defineProperty(window, 'Notification', { configurable: true, value: {
        permission: 'default', requestPermission: async () => { window.inboxPermissionRequests += 1; return 'granted' }
      } })
      const manager = {
        getSubscription: async () => window.inboxPushSubscription,
        subscribe: async options => {
          window.inboxPushSubscription = {
            endpoint: attributes.endpoint, options: { applicationServerKey: options.applicationServerKey },
            toJSON: () => ({endpoint: attributes.endpoint, keys: {p256dh: attributes.p256dh, auth: attributes.auth_key}}),
            unsubscribe: async () => { window.inboxPushSubscription = null; return true }
          }
          return window.inboxPushSubscription
        }
      }
      const registration = { pushManager: manager }
      Object.defineProperty(navigator, 'serviceWorker', { configurable: true, value: {
        getRegistration: async () => registration,
        register: async path => { window.inboxWorkerPath = path; return registration },
        ready: Promise.resolve(registration)
      } })
    JS
    assert_equal 0, page.evaluate_script("window.inboxPermissionRequests")
    click_button "Enable notifications on this device"
    assert_text "Notifications are enabled on this device"
    assert_equal 1, OrganizerPushSubscription.count
    assert_equal 1, page.evaluate_script("window.inboxPermissionRequests")
    assert_equal "/service-worker.js", page.evaluate_script("window.inboxWorkerPath")
    save_inbox_screenshot("organizer-inbox-notifications-enabled.png")
    click_button "Disable notifications on this device"
    assert_text "Notifications are off on this device."
    assert_equal 0, OrganizerPushSubscription.count
    assert_nil page.evaluate_script("window.inboxPushSubscription")
    save_inbox_screenshot("organizer-inbox-notifications-off.png")
  end

  test "missing server keys show a setup message without permission prompts" do
    visit edit_organizer_inbox_settings_path
    assert_text "Push notifications need server configuration."
    assert_no_button "Enable notifications on this device"
    fill_in "Receiving email address", with: "  new-address@example.com  "
    click_button "Save receiving address"
    assert_text "Receiving address saved."
    assert_equal "new-address@example.com", @conference.reload.inbound_email_address
  end

  test "reply review and conversation fit desktop and phone screens" do
    [ [ 1920, 1080 ], [ 390, 844 ], [ 320, 700 ] ].each do |width, height|
      page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: width, height: height, deviceScaleFactor: 1, mobile: false)
      visit organizer_incoming_email_path(@email)
      assert_current_path organizer_incoming_email_path(@email)
      fill_in "Your reply", with: "**Yes**, your dinner place is reserved."
      click_button "Review reply"
      assert_current_path preview_organizer_incoming_email_replies_path(@email)
      assert_selector "h1", text: "Review reply"
      assert_selector ".inbox-reviewed-reply strong", text: "Yes"
      assert_selector ".inbox-reviewed-reply blockquote", text: "I will arrive on Friday afternoon."
      assert page.evaluate_script("document.documentElement.scrollWidth <= window.innerWidth"), "Reply review must fit #{width}px"
      bounds = page.evaluate_script("['.inbox-reviewed-reply > p','.inbox-reviewed-reply blockquote'].map(s => document.querySelector(s).getBoundingClientRect().top)")
      assert_operator bounds.last, :>, bounds.first
      save_inbox_screenshot("inbox-reply-review-#{width}.png")
    end
    click_button "Send reply"
    assert_current_path organizer_incoming_email_path(@email)
    assert_text "Reply queued."
    assert_selector ".inbox-sent-reply", text: "your dinner place is reserved."
    assert_selector ".inbox-conversation", text: "I will arrive on Friday afternoon."
    assert_equal 1, InboxReply.count
    save_inbox_screenshot("inbox-conversation-320.png")
  end

  test "home page shows branded install guidance and accepts a browser install prompt" do
    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: 390, height: 844, deviceScaleFactor: 1, mobile: false)
    visit root_path
    assert_selector "[data-pwa-install-target='panel'] img", visible: true
    assert page.evaluate_script("document.documentElement.scrollWidth <= window.innerWidth")
    FileUtils.mkdir_p(Capybara.save_path)
    rect = page.evaluate_script("(() => { const r=document.querySelector('.pwa-install-card').getBoundingClientRect(); return {x:r.x+window.scrollX,y:r.y+window.scrollY,width:r.width,height:r.height,scale:1} })()")
    shot = page.driver.browser.execute_cdp("Page.captureScreenshot", format: "png", captureBeyondViewport: true, clip: rect)
    File.binwrite(File.join(Capybara.save_path, "pwa-install-390.png"), Base64.decode64(shot.fetch("data")))
    page.execute_script(<<~JS)
      const event = new Event('beforeinstallprompt', { cancelable: true })
      event.prompt = async () => { throw new Error('Use browser menu') }
      window.dispatchEvent(event)
    JS
    click_button "Install app"
    within "dialog[open]" do
      assert_text "iPhone or iPad:"
      assert_text "Tap Share, then Add to Home Screen."
      click_button "Close"
    end
    page.execute_script(<<~JS)
      window.installPromptCalls = 0
      const event = new Event('beforeinstallprompt', { cancelable: true })
      event.prompt = async () => { window.installPromptCalls += 1 }
      event.userChoice = Promise.resolve({ outcome: 'accepted' })
      window.dispatchEvent(event)
    JS
    click_button "Install app"
    assert_text "Installation started."
    assert_equal 1, page.evaluate_script("window.installPromptCalls")
    page.execute_script("window.dispatchEvent(new Event('appinstalled'))")
    assert_no_selector "[data-pwa-install-target='panel']"
  end

  test "service worker offers a public offline page without caching inbox content" do
    visit organizer_incoming_email_path(@email)
    ready = page.evaluate_async_script(<<~JS)
      const done = arguments[0]
      navigator.serviceWorker.ready.then(() => {
        if (navigator.serviceWorker.controller) return done(true)
        navigator.serviceWorker.addEventListener('controllerchange', () => done(true), { once: true })
      }).catch(() => done(false))
    JS
    assert ready
    paths = page.evaluate_async_script(<<~JS)
      const done = arguments[0]
      caches.open('idsw-talk-public-v1').then(cache => cache.keys()).then(keys => done(keys.map(key => new URL(key.url).pathname)))
    JS
    assert_equal [ "/offline.html", "/icons/icon-192.png", "/icons/icon-512.png", "/icons/maskable-512.png", "/icons/apple-touch-icon.png" ].sort, paths.sort
    workers = page.driver.browser.execute_cdp("Target.getTargets").fetch("targetInfos").select { |target| target.fetch("type") == "service_worker" }
    target = workers.find { |worker| worker.fetch("url").start_with?(page.current_url.split("/organizer/").first) }
    session = page.driver.browser.execute_cdp("Target.attachToTarget", targetId: target.fetch("targetId"), flatten: false).fetch("sessionId")
    page.driver.browser.execute_cdp("Target.sendMessageToTarget", sessionId: session, message: { id: 1, method: "Network.enable" }.to_json)
    page.driver.browser.execute_cdp("Target.sendMessageToTarget", sessionId: session, message: { id: 2, method: "Network.emulateNetworkConditions", params: { offline: true, latency: 0, downloadThroughput: 0, uploadThroughput: 0 } }.to_json)
    page.driver.browser.execute_cdp("Network.enable")
    page.driver.browser.execute_cdp("Network.emulateNetworkConditions", offline: true, latency: 0, downloadThroughput: 0, uploadThroughput: 0)
    visit organizer_incoming_email_path(@email)
    assert_text "You are offline."
    assert_no_text "Hello organizers."
    assert_equal 192, page.evaluate_script("document.querySelector('main img').naturalWidth")
    save_inbox_screenshot("pwa-offline.png")
    page.driver.browser.execute_cdp("Network.emulateNetworkConditions", offline: false, latency: 0, downloadThroughput: -1, uploadThroughput: -1)
    page.driver.browser.execute_cdp("Target.sendMessageToTarget", sessionId: session, message: { id: 3, method: "Network.emulateNetworkConditions", params: { offline: false, latency: 0, downloadThroughput: -1, uploadThroughput: -1 } }.to_json)
    visit organizer_incoming_email_path(@email)
    assert_text "Hello organizers."
  ensure
    if session
      page.driver.browser.execute_cdp("Target.sendMessageToTarget", sessionId: session, message: { id: 3, method: "Network.emulateNetworkConditions", params: { offline: false, latency: 0, downloadThroughput: -1, uploadThroughput: -1 } }.to_json)
      page.driver.browser.execute_cdp("Target.detachFromTarget", sessionId: session)
    end
    page.driver.browser.execute_cdp("Network.emulateNetworkConditions", offline: false, latency: 0, downloadThroughput: -1, uploadThroughput: -1)
  end

  private

  def save_inbox_screenshot(filename)
    browser = page.driver.browser
    size = browser.execute_cdp("Page.getLayoutMetrics").fetch("cssContentSize")
    result = browser.execute_cdp("Page.captureScreenshot", format: "png", captureBeyondViewport: true,
      clip: { x: 0, y: 0, width: size.fetch("width"), height: size.fetch("height"), scale: 1 })
    FileUtils.mkdir_p(Capybara.save_path)
    File.binwrite(File.join(Capybara.save_path, filename), Base64.decode64(result.fetch("data")))
  end
end
