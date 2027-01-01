require "test_helper"

class SpeakerCommunicationsTest < ActionDispatch::IntegrationTest
  setup do
    Conference.destroy_all
    @conference = Conference.create!(name: "Communication test", slug: "communications", timezone: "Asia/Jakarta")
    @conference.email_templates.create!(template_key: "login_link", subject: "Login", body: "%{login_url}")
    post session_path, params: { email: "mail-organizer@example.com" }
    get URI.parse(EmailDelivery.last.body_snapshot).request_uri
    follow_redirect!
    @organizer = User.find_by!(email: "mail-organizer@example.com")
    @organizer.ensure_role!(:organizer, @conference)
    UserSession.last.elevate!
    @list = @conference.speaker_mailing_lists.create!(name: "Travel details", subject: "Your trip", body: "# Welcome\n\n**Hello** [Details](https://example.com/details)")
    user = User.create!(email: "mail-speaker@example.com")
    profile = user.create_speaker_profile!(name: "Speaker", bio: "Bio", location: "Jakarta")
    @talk = @conference.proposals.create!(speaker_profile: profile, title: "Talk")
    @talk.update_columns(status: "submitted", submitted_at: Time.current, decision: "accepted")
  end

  test "create rename and edit a saved list and message" do
    get organizer_speaker_mailing_lists_path
    assert_response :success
    post organizer_speaker_mailing_lists_path, params: { speaker_mailing_list: { name: "Logistics" } }
    list = SpeakerMailingList.last
    assert_redirected_to organizer_speaker_mailing_list_path(list)
    patch organizer_speaker_mailing_list_path(list), params: { speaker_mailing_list: { name: "Arrival", subject: "Welcome", body: "**Hello**" } }
    assert_equal "Arrival", list.reload.name
    assert_equal "**Hello**", list.body
    get organizer_speaker_mailing_list_path(list)
    assert_response :success
    assert_select "h1", "Arrival"
  end

  test "criteria combine and repeated additions deduplicate main speakers" do
    add_speakers(organizer_decision: "accepted", confirmation_state: "confirmed")
    assert_empty @list.recipients
    invitation, = TalkInvitation.create_with_token!(proposal: @talk)
    invitation.update!(confirmed_at: Time.current)
    2.times { add_speakers(organizer_decision: "accepted", confirmation_state: "confirmed") }
    assert_equal [ "mail-speaker@example.com" ], @list.recipients.pluck(:email)
    post add_recipient_organizer_speaker_mailing_list_path(@list), params: { recipient: { name: "Guest", email: " GUEST@example.com " } }
    assert_equal 2, @list.recipients.count
    recipient = @list.recipients.find_by!(email: "guest@example.com")
    delete remove_recipient_organizer_speaker_mailing_list_path(@list), params: { recipient_id: recipient.id }
    assert_equal 1, @list.recipients.count
    add_speakers(organizer_decision: "invalid")
    assert_response :bad_request
    add_speakers(confirmation_state: "invalid")
    assert_response :bad_request
  end

  test "review is required and sends frozen html and text once per confirmation" do
    @list.recipients.create!(email: "guest@example.com")
    assert_no_difference "EmailDelivery.count" do
      post send_email_organizer_speaker_mailing_list_path(@list)
    end
    @conference.update!(inbound_email_address: "saved-inbox@example.com")
    token = review
    assert_difference "EmailDelivery.count", 1 do
      post send_email_organizer_speaker_mailing_list_path(@list), params: { confirmation: token }
    end
    delivery = EmailDelivery.last
    assert_equal "guest@example.com", delivery.recipient_email
    assert_equal @list.body, delivery.body_snapshot
    assert_includes delivery.metadata_json.fetch("html_body"), "<strong>Hello</strong>"
    assert_equal "saved-inbox@example.com", delivery.metadata_json.fetch("reply_to")
    assert_instance_of SpeakerMailing, delivery.deliverable
    assert_no_difference "EmailDelivery.count" do
      post send_email_organizer_speaker_mailing_list_path(@list), params: { confirmation: token }
    end
    @conference.update!(inbound_email_address: "later-inbox@example.com")
    assert_equal "saved-inbox@example.com", delivery.reload.metadata_json.fetch("reply_to")
    @list.update!(body: "A later draft")
    assert_includes delivery.reload.body_snapshot, "**Hello**"
  end

  test "changed recipients or content invalidate reviewed messages" do
    @list.recipients.create!(email: "guest@example.com")
    token = review
    @list.recipients.create!(email: "second@example.com")
    assert_no_difference "EmailDelivery.count" do
      post send_email_organizer_speaker_mailing_list_path(@list), params: { confirmation: token }
    end
    token = review
    @list.update!(subject: "Changed")
    assert_no_difference "EmailDelivery.count" do
      post send_email_organizer_speaker_mailing_list_path(@list), params: { confirmation: token }
    end
  end

  test "a changed receiving address invalidates the reviewed Reply-To" do
    @list.recipients.create!(email: "guest@example.com")
    token = review
    @conference.update!(inbound_email_address: "new-inbox@example.com")
    assert_no_difference "EmailDelivery.count" do
      post send_email_organizer_speaker_mailing_list_path(@list), params: { confirmation: token }
    end
  end

  test "foreign lists and recipient ids are inaccessible" do
    other = Conference.create!(name: "Other", slug: "other-mail", timezone: "Asia/Jakarta")
    foreign = other.speaker_mailing_lists.create!(name: "Foreign")
    recipient = foreign.recipients.create!(email: "foreign@example.com")
    get organizer_speaker_mailing_list_path(foreign)
    assert_response :not_found
    delete remove_recipient_organizer_speaker_mailing_list_path(@list), params: { recipient_id: recipient.id }
    assert_response :not_found
    assert recipient.reload
    delete session_path
    get organizer_speaker_mailing_lists_path
    assert_response :redirect
  end

  test "bulk add excludes drafts and foreign talks and respects talk type" do
    format = @conference.session_formats.create!(name: "Workshop", default_duration_minutes: 60)
    @talk.update_columns(session_format_id: format.id)
    other = Conference.create!(name: "Other scope", slug: "mail-other-scope", timezone: "Asia/Jakarta")
    user = User.create!(email: "excluded@example.com")
    profile = user.create_speaker_profile!(name: "Excluded", bio: "Bio", location: "Jakarta")
    @conference.proposals.create!(speaker_profile: profile, title: "Draft")
    foreign = other.proposals.create!(speaker_profile: profile, title: "Foreign")
    foreign.update_columns(status: "submitted", decision: "accepted")
    add_speakers(session_format_id: format.id.to_s, organizer_decision: "rejected")
    assert_empty @list.recipients
    add_speakers(session_format_id: format.id.to_s, organizer_decision: "accepted")
    assert_equal [ "mail-speaker@example.com" ], @list.recipients.pluck(:email)
    add_speakers({})
    assert_equal 1, @list.recipients.count
    foreign_format = other.session_formats.create!(name: "Foreign", default_duration_minutes: 30)
    add_speakers(session_format_id: foreign_format.id.to_s)
    assert_response :bad_request
  end

  test "speaker access cannot read lists or send messages" do
    User.create!(email: "other-organizer@example.com").ensure_role!(:organizer, @conference)
    @organizer.user_roles.destroy_all
    get organizer_speaker_mailing_lists_path
    assert_redirected_to root_path
    assert_no_difference "EmailDelivery.count" do
      post send_email_organizer_speaker_mailing_list_path(@list)
      assert_redirected_to root_path
    end
  end

  test "preview removes unsafe markdown html and links" do
    @list.update!(body: "<script>alert(1)</script>\n\n[bad](javascript:alert(1))\n\n**Safe**")
    @list.recipients.create!(email: "guest@example.com")
    review
    assert_select "main script", count: 0
    assert_select "main a[href^='javascript:']", count: 0
    assert_select "strong", "Safe"
  end

  private

  def add_speakers(filters)
    post add_speakers_organizer_speaker_mailing_list_path(@list), params: filters
  end

  def review
    get preview_organizer_speaker_mailing_list_path(@list)
    assert_response :success
    css_select("input[name='confirmation']").first["value"]
  end
end
