module ApplicationHelper
  MARKDOWN_TAGS = %w[h1 h2 h3 h4 h5 h6 p br ul ol li strong em a blockquote code pre hr].freeze
  MARKDOWN_ATTRIBUTES = %w[href title].freeze

  def organizer_unread_email_count
    @organizer_unread_email_count ||= organizer? ? current_conference.incoming_emails.unread_by(current_user).count : 0
  end

  def page_title(title)
    content_for(:title, "#{title} - IDSW Talks")
  end

  def navigation_link_to(label, path)
    link_to label, path, aria: (current_page?(path) ? { current: "page" } : {})
  end

  def invitation_deadline(invitation)
    zone = ActiveSupport::TimeZone[invitation.proposal.conference.timezone] || Time.zone
    "#{l(invitation.expires_at.in_time_zone(zone), format: :long)} (#{zone.tzinfo.name})"
  end

  def organizer_restricted_page?
    controller_path.start_with?("organizer/")
  end

  def field_errors(record, attribute)
    return if record.errors[attribute].blank?

    tag.p(record.errors[attribute].to_sentence, class: "field-error")
  end

  def render_markdown(text)
    html = Commonmarker.to_html(
      text.to_s.encode(Encoding::UTF_8),
      options: { render: { hardbreaks: false, unsafe: false } },
      plugins: { syntax_highlighter: nil }
    )
    sanitize(html, tags: MARKDOWN_TAGS, attributes: MARKDOWN_ATTRIBUTES)
  end

  def email_body_preview(delivery)
    body = delivery.body_snapshot.to_s.gsub(%r{magic_links/[A-Za-z0-9_\-]+}, "magic_links/[hidden]")
    truncate(body, length: 360)
  end

  def audit_json_preview(value)
    return "-" if value.blank?

    json = JSON.pretty_generate(value)
      .gsub(%r{magic_links/[A-Za-z0-9_\-]+}, "magic_links/[hidden]")
      .gsub(/([A-Fa-f0-9]{32,})/, "[redacted]")
    truncate(json, length: 700)
  end
end
