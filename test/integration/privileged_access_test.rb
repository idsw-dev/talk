require "test_helper"

class PrivilegedAccessTest < ActionDispatch::IntegrationTest
  setup do
    Conference.destroy_all
    @conference = Conference.create!(name: "IDSW 2026", slug: "idsw-2026", timezone: "Asia/Jakarta")
    @conference.create_cfp_setting!
    @conference.email_templates.create!(template_key: "login_link", subject: "Login", body: "%{login_url}")
  end

  test "magic-link-only organizer keeps speaker access but is denied organizer access" do
    organizer = sign_in_as("organizer@example.com")
    organizer.ensure_role!(:organizer, @conference)

    get speaker_dashboard_path
    assert_response :success

    get organizer_submissions_path
    assert_redirected_to new_passkey_verification_path(return_to: organizer_submissions_path)
    follow_redirect!
    assert_includes response.body, "No passkey is enrolled"
  end

  test "an elevated organizer can use organizer routes" do
    organizer = sign_in_as("elevated-organizer@example.com")
    organizer.ensure_role!(:organizer, @conference)
    UserSession.last.elevate!

    get organizer_submissions_path

    assert_response :success
  end

  test "owner inherits organizer access only after elevation" do
    owner = sign_in_as("owner@example.com")
    owner.ensure_role!(:owner, @conference)

    get organizer_submissions_path
    assert_redirected_to new_passkey_verification_path(return_to: organizer_submissions_path)

    UserSession.last.elevate!
    get organizer_submissions_path
    assert_response :success
  end

  test "owner does not inherit the narrower program lead role" do
    owner = sign_in_as("owner-without-program-role@example.com")
    owner.ensure_role!(:owner, @conference)
    UserSession.last.elevate!

    get program_lead_comparison_path

    assert_redirected_to root_path
  end

  private

  def sign_in_as(email)
    post session_path, params: { email: email }
    get URI.parse(EmailDelivery.last.body_snapshot).request_uri
    follow_redirect!
    User.find_by!(email: email)
  end
end
