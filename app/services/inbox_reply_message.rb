class InboxReplyMessage
  class Error < StandardError; end
  PURPOSE = "inbox-reply"

  attr_reader :email, :body

  def initialize(email, body)
    @email = email
    @body = body.to_s.strip
  end

  def review(user)
    nonce = SecureRandom.uuid
    snapshot = snapshot(nonce)
    confirmation = verifier.generate({ "email_id" => email.id, "user_id" => user.id, "nonce" => nonce,
      "digest" => Digest::SHA256.hexdigest(snapshot.to_json) }, expires_in: 20.minutes, purpose: PURPOSE)
    [ snapshot, confirmation ]
  end

  def queue!(user, confirmation)
    reviewed = verifier.verified(confirmation.to_s, purpose: PURPOSE)
    unless reviewed && reviewed["email_id"] == email.id && reviewed["user_id"] == user.id && IncomingEmail::PROVIDER_ID.match?(reviewed["nonce"].to_s)
      raise Error, "Review the reply before sending. The review may have expired."
    end
    email.with_lock do
      data = snapshot(reviewed.fetch("nonce"))
      raise Error, "The reply or email settings changed. Review the reply again." unless Digest::SHA256.hexdigest(data.to_json) == reviewed["digest"]
      existing = email.inbox_replies.find_by(submission_token: reviewed.fetch("nonce"))
      return existing if existing

      reply = email.inbox_replies.create!(user: user, submission_token: reviewed.fetch("nonce"), body: body,
        recipient_email: data.fetch("recipient"), subject: data.fetch("subject"), message_id: data.fetch("headers").fetch("Message-ID"), thread_key: data.fetch("thread_key"))
      reply.email_deliveries.create!(conference: email.conference, template_key: "inbox_reply", recipient_email: reply.recipient_email,
        subject: reply.subject, body_snapshot: data.fetch("text"), status: "pending", variables_json: {},
        delivery_mode: ENV.fetch("EMAIL_DELIVERY_MODE", Rails.env.production? ? "real" : "simulate"), provider: ENV.fetch("EMAIL_PROVIDER", "resend"),
        metadata_json: { "html_body" => data.fetch("html"), "reply_to" => data.fetch("reply_to"), "from_email" => data.fetch("from"), "headers" => data.fetch("headers") })
      reply
    end
  end

  def snapshot(nonce)
    raise Error, "Import the email content before replying." unless email.status == "imported"
    raise Error, "Write a reply of 1 to 20,000 characters." if body.blank? || body.length > 20_000
    reply_to = email.conference.inbound_email_address
    raise Error, "Set the receiving address in Inbox settings before replying." if reply_to.blank?
    headers = InboxEmailHeaders.new(email)
    raise Error, "The original message ID is missing or invalid. This email cannot be replied to in a thread." unless headers.message_id
    subject = email.display_subject.gsub(/[\r\n]+/, " ")
    subject = "Re: #{subject}" unless subject.match?(/\ARe:/i)
    from = ENV.fetch("DEFAULT_FROM_EMAIL", email.conference.contact_email.presence || "noreply@example.com")
    domain = Mail::Address.new(from).domain
    raise Error, "The sending address is invalid." unless domain.present? && domain.match?(/\A[a-z0-9.-]+\z/i)
    quote = quoted_text
    heading = "On #{email.received_at.utc.strftime('%Y-%m-%d %H:%M UTC')}, #{email.from_address.to_s.gsub(/[\r\n]+/, ' ')} wrote:"
    helpers = ApplicationController.helpers
    html = helpers.render_markdown(body).to_s + helpers.tag.blockquote(helpers.tag.p(heading) + helpers.tag.pre(quote, style: "white-space: pre-wrap; overflow-wrap: anywhere;"), style: "border-left: 3px solid #cbd5e1; margin: 24px 0; padding-left: 16px;", tabindex: 0, "aria-label" => "Original message").to_s
    { "recipient" => headers.recipient, "subject" => subject.truncate(998), "from" => from, "reply_to" => reply_to,
      "thread_key" => email.conversation_key,
      "headers" => { "In-Reply-To" => headers.message_id, "References" => headers.reply_references, "Message-ID" => "<#{nonce}@#{domain}>" },
      "text" => "#{body}\n\n#{heading}\n#{quote.lines.map { |line| "> #{line.chomp}" }.join("\n")}", "html" => html }
  rescue InboxEmailHeaders::Error, Mail::Field::ParseError => error
    raise Error, error.is_a?(InboxEmailHeaders::Error) ? error.message : "The sending address is invalid."
  end

  private

  def verifier
    Rails.application.message_verifier(PURPOSE)
  end

  def quoted_text
    text = email.text_body
    if text.blank?
      fragment = Loofah.fragment(email.html_body.to_s)
      fragment.css("script,style,iframe,object,form").remove
      fragment.css("br").each { |node| node.replace("\n") }
      fragment.css("p,div,li,h1,h2,h3,tr").each { |node| node.add_next_sibling("\n") }
      text = fragment.text.strip
    end
    text.to_s.truncate(100_000, omission: "\n[Original message shortened.]")
  end
end
