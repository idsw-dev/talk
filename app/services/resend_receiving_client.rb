class ResendReceivingClient
  class Error < StandardError; end

  def configured?
    api_key.present?
  end

  def email(id)
    get("/emails/receiving/#{identifier(id)}?html_format=cid")
  end

  def attachments(id)
    results = []
    cursor = nil
    loop do
      query = { limit: 100 }
      query[:after] = identifier(cursor) if cursor
      page = get("/emails/receiving/#{identifier(id)}/attachments?#{query.to_query}")
      rows = page.fetch("data")
      results.concat(rows)
      break unless page["has_more"]
      raise Error, "Invalid attachment pagination" if rows.empty? || results.size > 100
      next_cursor = rows.last.fetch("id")
      raise Error, "Invalid attachment pagination" if next_cursor == cursor
      cursor = next_cursor
    end
    results
  end

  def list(after: nil)
    query = { limit: 100 }
    query[:after] = identifier(after) if after.present?
    get("/emails/receiving?#{query.to_query}")
  end

  def download(url)
    uri = URI.parse(url)
    response = SafeHttpClient.request(uri, Net::HTTP::Get.new(uri), limit: 40.megabytes)
    raise Error, "Attachment download failed (HTTP #{response.code})" unless response.code == 200

    response.body
  rescue URI::InvalidURIError
    raise Error, "Attachment download URL is invalid"
  end

  private

  def api_key
    ENV["RESEND_RECEIVING_API_KEY"].presence || ENV["RESEND_API_KEY"]
  end

  def identifier(value)
    raise Error, "Invalid received email identifier" unless IncomingEmail::PROVIDER_ID.match?(value.to_s)
    value
  end

  def get(path)
    raise Error, "A Resend API key with receiving access is required" unless configured?

    uri = URI("https://api.resend.com#{path}")
    request = Net::HTTP::Get.new(uri)
    request["Authorization"] = "Bearer #{api_key}"
    response = SafeHttpClient.request(uri, request)
    raise Error, "Resend receiving request failed (HTTP #{response.code})" unless response.code == 200

    JSON.parse(response.body)
  rescue JSON::ParserError
    raise Error, "Resend returned an invalid response"
  end
end
