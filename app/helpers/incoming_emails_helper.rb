module IncomingEmailsHelper
  EMAIL_TAGS = %w[p br div span strong b em i u ul ol li blockquote pre code h1 h2 h3 h4 h5 h6 table thead tbody tr th td hr a].freeze

  def incoming_email_html(email)
    fragment = Loofah.fragment(email.html_body.to_s)
    fragment.css("script,style,iframe,object,form").remove
    sanitize(fragment.to_s, tags: EMAIL_TAGS, attributes: %w[href title colspan rowspan])
  end
end
