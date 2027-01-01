require "application_system_test_case"

class HealthTest < ApplicationSystemTestCase
  test "home page loads" do
    visit root_path

    assert_text "IDSW"
  end
end
