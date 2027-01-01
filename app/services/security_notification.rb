require "ipaddr"

class SecurityNotification
  def self.enqueue!(user:, event:, conference:, request_context: {})
    template = conference.email_templates.find_or_create_by!(template_key: "security_notification") do |record|
      record.subject = "Security notice: %{event}"
      record.body = "A security action occurred on your IDSW Talks account.\n\nAction: %{event}\nTime: %{time}\nBrowser: %{browser}\nIP: %{ip}\n\nNo action link is included in this message."
    end
    EmailDeliveryService.enqueue!(
      conference: conference,
      template_key: template.template_key,
      recipient_email: user.email,
      variables: {
        event: event,
        time: Time.current.to_fs(:long),
        browser: request_context[:user_agent].presence || "Unknown browser",
        ip: approximate_ip(request_context[:ip])
      },
      deliverable: user
    )
  rescue StandardError => error
    Rails.logger.warn("Security notification queue failed: #{error.class}")
    nil
  end


  def self.approximate_ip(ip)
    address = IPAddr.new(ip.to_s)
    if address.ipv4?
      address.mask(24).to_s.sub(/\.0\z/, ".x")
    else
      "#{address.mask(48)}/48"
    end
  rescue IPAddr::InvalidAddressError
    "Unknown network"
  end
end
