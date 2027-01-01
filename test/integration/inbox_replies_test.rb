require "test_helper"
require_relative "../support/inbox_test_support"

class InboxRepliesTest < ActionDispatch::IntegrationTest
  include InboxTestSupport
  include ActiveJob::TestHelper

  setup do
    setup_inbox_environment
    @conference = make_inbox_conference
    @user = sign_in_inbox_organizer(@conference)
    @email = incoming_email(@conference)
    @email.update!(status: "imported", imported_at: Time.current, text_body: "Can I join the speaker dinner?\nMy reference is <script>private text</script>.",
      html_body: "<p>Can I join?</p><img src='https://tracker.example.com/pixel'>",
      headers_json: { "Reply-To" => "Speaker <travel@example.com>", "References" => "<root@example.com>" })
  end

  teardown { restore_inbox_environment }

  test "reply is reviewed above quoted original then queued once with frozen threading headers" do
    body = "**Yes**, we reserved your place."
    token = review(body)
    assert_select ".inbox-reviewed-reply strong", text: "Yes"
    assert_select ".inbox-reviewed-reply blockquote", text: /Can I join the speaker dinner/
    assert_select ".inbox-reviewed-reply script, .inbox-reviewed-reply img", count: 0
    assert_select "dd", text: "travel@example.com"
    assert_equal "no-store", response.headers["Cache-Control"]
    assert_equal "same-origin", response.headers["Referrer-Policy"]
    assert_difference [ "InboxReply.count", "EmailDelivery.count" ], 1 do
      post organizer_incoming_email_replies_path(@email), params: { reply: { body: body, recipient: "wrong@example.com" }, confirmation: token }
      assert_redirected_to organizer_incoming_email_path(@email)
    end
    reply = InboxReply.last
    delivery = reply.email_deliveries.sole
    assert_enqueued_with(job: EmailDeliveryJob, args: [ delivery ])
    assert_equal "travel@example.com", delivery.recipient_email
    assert_equal "Re: #{@email.subject}", delivery.subject
    assert_equal @email.message_id, delivery.metadata_json.fetch("headers").fetch("In-Reply-To")
    assert_equal "<root@example.com> #{@email.message_id}", delivery.metadata_json.fetch("headers").fetch("References")
    assert_equal reply.message_id, delivery.metadata_json.fetch("headers").fetch("Message-ID")
    assert_equal @conference.inbound_email_address, delivery.metadata_json.fetch("reply_to")
    assert_match /\A\*\*Yes\*\*/, delivery.body_snapshot
    assert_includes delivery.body_snapshot, "> Can I join the speaker dinner?"
    assert_no_difference [ "InboxReply.count", "EmailDelivery.count" ] do
      post organizer_incoming_email_replies_path(@email), params: { reply: { body: body }, confirmation: token }
    end
    get organizer_incoming_email_path(@email)
    assert_select ".inbox-sent-reply", text: /pending/
    assert_select ".inbox-sent-reply strong", text: "Yes"
    EmailDeliveryService.perform!(delivery)
    get organizer_incoming_email_path(@email)
    assert_select ".inbox-sent-reply", text: /sent/
  end

  test "missing changed expired and foreign confirmation cannot send" do
    assert_no_difference "EmailDelivery.count" do
      post organizer_incoming_email_replies_path(@email), params: { reply: { body: "Unreviewed" } }
      assert_response :unprocessable_entity
    end
    token = review("Reviewed")
    assert_no_difference "EmailDelivery.count" do
      post organizer_incoming_email_replies_path(@email), params: { reply: { body: "Changed" }, confirmation: token }
      assert_response :unprocessable_entity
    end
    @conference.update!(inbound_email_address: "new@example.com")
    assert_no_difference "EmailDelivery.count" do
      post organizer_incoming_email_replies_path(@email), params: { reply: { body: "Reviewed" }, confirmation: token }
      assert_response :unprocessable_entity
    end
    token = review("Reviewed")
    travel 21.minutes do
      assert_no_difference "EmailDelivery.count" do
        post organizer_incoming_email_replies_path(@email), params: { reply: { body: "Reviewed" }, confirmation: token }
        assert_response :unprocessable_entity
      end
    end
    other = Conference.create!(name: "Other", slug: "other-reply", timezone: "Asia/Jakarta", inbound_email_address: "foreign@example.com")
    foreign = incoming_email(other, to: "foreign@example.com")
    post preview_organizer_incoming_email_replies_path(foreign), params: { reply: { body: "Forbidden" } }
    assert_response :not_found
    second = User.create!(email: "second-reply-organizer@example.com")
    second.ensure_role!(:organizer, @conference)
    @user.user_roles.destroy_all
    post organizer_incoming_email_replies_path(@email), params: { reply: { body: "Reviewed" }, confirmation: token }
    assert_redirected_to root_path
  end

  test "invalid addresses message IDs configuration and oversized drafts fail without sending" do
    [ "one@example.com, two@example.com", "one@example.com\r\nBcc: bad@example.com", "not an address" ].each do |address|
      @email.update!(headers_json: { "Reply-To" => address })
      post preview_organizer_incoming_email_replies_path(@email), params: { reply: { body: "Hello" } }
      assert_response :unprocessable_entity
      assert_select "input[value='Send reply']", count: 0
    end
    @email.update!(headers_json: {}, message_id: nil)
    post preview_organizer_incoming_email_replies_path(@email), params: { reply: { body: "Hello" } }
    assert_response :unprocessable_entity
    assert_match /message ID is missing/, response.body
    @email.update!(message_id: "<valid@example.com>")
    post preview_organizer_incoming_email_replies_path(@email), params: { reply: { body: "x" * 20_001 } }
    assert_response :unprocessable_entity
    @conference.update!(inbound_email_address: nil)
    post preview_organizer_incoming_email_replies_path(@email), params: { reply: { body: "Hello" } }
    assert_response :unprocessable_entity
    assert_equal 0, InboxReply.count
  end

  test "conversation follows references and outgoing message IDs without crossing conferences" do
    token = review("We have your RSVP")
    post organizer_incoming_email_replies_path(@email), params: { reply: { body: "We have your RSVP" }, confirmation: token }
    reply = InboxReply.last
    followup = incoming_email(@conference, subject: "Re: Speaker arrival")
    followup.update!(status: "imported", imported_at: Time.current, text_body: "Thank you for confirming.", headers_json: { "In-Reply-To" => reply.message_id })
    assert_equal @email.conversation_key, followup.conversation_key
    other = Conference.create!(name: "Other", slug: "other-thread", timezone: "Asia/Jakarta", inbound_email_address: "foreign@example.com")
    foreign = incoming_email(other, to: "foreign@example.com", subject: "Private foreign thread")
    foreign.update!(headers_json: { "References" => "<root@example.com>" })
    get organizer_incoming_email_path(followup)
    assert_select ".inbox-conversation", text: /Can I join the speaker dinner/
    assert_select ".inbox-conversation", text: /We have your RSVP/
    assert_select ".inbox-conversation", text: /Thank you for confirming/
    assert_no_match /Private foreign thread/, response.body
    @conference.incoming_emails.update_all(thread_key: nil)
    get organizer_incoming_email_path(@email)
    assert_select ".inbox-conversation", text: /Thank you for confirming/
    assert_not @email.read_by?(@user)
  end

  test "late parent headers merge provisional children and replies within the conference" do
    [ true, false ].each_with_index do |parent_id_known, index|
      root_id = "<late-root-#{index}@example.com>"
      parent_id = "<late-parent-#{index}@example.com>"
      root = incoming_email(@conference)
      root.update!(status: "imported", imported_at: Time.current, message_id: root_id, headers_json: {}, text_body: "Root message")
      parent = IncomingEmailIngestion.receive!(inbox_data.merge("message_id" => parent_id_known ? parent_id : nil))
      child = incoming_email(@conference)
      child.update!(status: "imported", imported_at: Time.current, text_body: "Early child", headers_json: { "In-Reply-To" => parent_id })
      draft = InboxReplyMessage.new(child, "Reply before parent import")
      _, confirmation = draft.review(@user)
      sent = draft.queue!(@user, confirmation)
      provisional = child.thread_key
      foreign_conference = Conference.create!(name: "Foreign", slug: "late-foreign-#{index}", timezone: "Asia/Jakarta", inbound_email_address: "foreign#{index}@example.com")
      foreign = incoming_email(foreign_conference, to: foreign_conference.inbound_email_address)
      foreign.update!(headers_json: { "In-Reply-To" => parent_id })
      assert_equal provisional, foreign.thread_key
      parent.update!(status: "imported", imported_at: Time.current, message_id: parent_id, headers_json: { "References" => root_id })
      assert_equal root.conversation_key, parent.reload.conversation_key
      assert_equal root.conversation_key, child.reload.conversation_key
      assert_equal root.conversation_key, sent.reload.thread_key
      assert_equal provisional, foreign.reload.thread_key
      assert_includes root.conversation_messages.ids, child.id
      assert_not_includes root.conversation_messages.ids, foreign.id
    end
  end

  test "legacy backfill merges a child saved before its parent" do
    parent = incoming_email(@conference)
    parent.update!(status: "imported", imported_at: Time.current, headers_json: { "References" => "<legacy-root@example.com>" })
    child = incoming_email(@conference)
    child.update!(status: "imported", imported_at: Time.current, headers_json: { "In-Reply-To" => parent.message_id })
    @conference.incoming_emails.where(id: [ parent.id, child.id ]).update_all(thread_key: nil)
    child.reload.save!
    parent.reload.save!
    assert_equal parent.reload.conversation_key, child.reload.conversation_key
  end

  test "html only original is quoted as safe text and headers are bounded" do
    @email.update!(text_body: nil, html_body: "<p>Arrival at noon</p><script>private script</script><img src='https://tracker.example.com'>",
      headers_json: { "References" => (1..30).map { |i| "<#{'a' * 30}#{i}@example.com>" }.join(" ") })
    snapshot, = InboxReplyMessage.new(@email, "Thanks").review(@user)
    assert_includes snapshot.fetch("text"), "> Arrival at noon"
    assert_not_includes snapshot.fetch("html"), "private script"
    assert_not_includes snapshot.fetch("html"), "tracker.example.com"
    assert_operator snapshot.fetch("headers").fetch("References").bytesize, :<=, 900
    assert snapshot.fetch("headers").fetch("References").start_with?("<#{'a' * 30}1@example.com>")
  end

  test "reply retry keeps the reviewed quote recipient and headers" do
    token = review("Saved reply")
    post organizer_incoming_email_replies_path(@email), params: { reply: { body: "Saved reply" }, confirmation: token }
    delivery = InboxReply.last.email_deliveries.sole
    delivery.update!(status: "failed", failed_at: Time.current, error_message: "Controlled failure")
    @conference.update!(inbound_email_address: "later@example.com")
    retry_delivery = EmailDeliveryService.retry!(delivery)
    assert_equal delivery.metadata_json.fetch("headers"), retry_delivery.metadata_json.fetch("headers")
    assert_equal "cfp@example.com", retry_delivery.metadata_json.fetch("reply_to")
    assert_equal delivery.body_snapshot, retry_delivery.body_snapshot
    assert_equal delivery.recipient_email, retry_delivery.recipient_email
  end

  test "reply preview and send retain browser CSRF protection" do
    previous = ActionController::Base.allow_forgery_protection
    ActionController::Base.allow_forgery_protection = true
    assert_no_difference "InboxReply.count" do
      post preview_organizer_incoming_email_replies_path(@email), params: { reply: { body: "Forged preview" } }
      assert_response :unprocessable_entity
      post organizer_incoming_email_replies_path(@email), params: { reply: { body: "Forged send" } }
      assert_response :unprocessable_entity
    end
  ensure
    ActionController::Base.allow_forgery_protection = previous
  end

  test "review confirmation belongs to its organizer and pending reply jobs recover" do
    token = review("Recoverable reply")
    post organizer_incoming_email_replies_path(@email), params: { reply: { body: "Recoverable reply" }, confirmation: token }
    delivery = InboxReply.last.email_deliveries.sole
    delivery.update_columns(updated_at: 6.minutes.ago)
    clear_enqueued_jobs
    assert_enqueued_with(job: EmailDeliveryJob, args: [ delivery ]) { ReconcileInboxJob.perform_now }
    other = User.create!(email: "reply-token-owner@example.com")
    other.ensure_role!(:organizer, @conference)
    login, = LoginToken.issue!(email: other.email, ip: "127.0.0.1", user_agent: "Reply token test")
    get magic_link_path(login)
    UserSession.last.elevate!
    assert_no_difference "InboxReply.count" do
      post organizer_incoming_email_replies_path(@email), params: { reply: { body: "Recoverable reply" }, confirmation: token }
      assert_response :unprocessable_entity
    end
  end

  private

  def review(body)
    post preview_organizer_incoming_email_replies_path(@email), params: { reply: { body: body } }
    assert_response :success
    css_select("input[name='confirmation']").sole["value"]
  end
end
