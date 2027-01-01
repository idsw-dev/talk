require "test_helper"

class ApplicationSystemTestCase < ActionDispatch::SystemTestCase
  Capybara.save_path = File.join(ENV.fetch("IDSW_CI_ROOT"), "screenshots") if ENV["IDSW_CI_ROOT"]
  driven_by :selenium, using: :headless_chrome, screen_size: [ 1400, 1400 ] do |options|
    options.binary = ENV["IDSW_TEST_CHROME_BINARY"] if ENV["IDSW_TEST_CHROME_BINARY"].present?
  end
end
