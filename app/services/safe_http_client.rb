require "net/http"
require "resolv"
require "ipaddr"

# Pin a verified public address while retaining the host for TLS verification.
class SafeHttpClient
  class Error < StandardError; end
  Response = Data.define(:code, :body, :headers)
  BLOCKED_NETWORKS = %w[0.0.0.0/8 10.0.0.0/8 100.64.0.0/10 127.0.0.0/8 169.254.0.0/16 172.16.0.0/12 192.0.0.0/24 192.0.2.0/24 192.168.0.0/16 198.18.0.0/15 198.51.100.0/24 203.0.113.0/24 224.0.0.0/4 240.0.0.0/4 ::/96 ::1/128 fc00::/7 fe80::/10 ff00::/8 2001:db8::/32 2001::/32 2002::/16].map { |network| IPAddr.new(network) }.freeze

  def self.request(uri, request, limit: 10.megabytes)
    raise Error, "The remote URL is too long" if uri.to_s.bytesize > 8192
    raise Error, "Only HTTPS on port 443 is allowed" unless uri.is_a?(URI::HTTPS) && uri.port == 443 && uri.userinfo.nil? && uri.fragment.nil?

    addresses = Resolv.getaddresses(uri.hostname)
    raise Error, "The remote host has no public address" if addresses.empty? || addresses.any? { |address| !public_address?(address) }

    http = Net::HTTP.new(uri.hostname, 443, nil)
    http.ipaddr = addresses.find { |address| IPAddr.new(address).ipv4? } || addresses.first
    http.use_ssl = true
    http.open_timeout = 5
    http.read_timeout = 15
    http.write_timeout = 10
    http.max_retries = 0
    result = nil
    http.start do
      http.request(request) do |response|
        body = +"".b
        response.read_body do |chunk|
          raise Error, "The remote response is too large" if body.bytesize + chunk.bytesize > limit
          body << chunk
        end
        result = Response.new(code: response.code.to_i, body: body, headers: response.to_hash)
      end
    end
    result
  end

  def self.public_address?(address)
    ip = IPAddr.new(address).native
    return false unless ip.ipv4? || IPAddr.new("2000::/3").include?(ip)
    BLOCKED_NETWORKS.none? { |network| network.include?(ip) }
  rescue IPAddr::InvalidAddressError
    false
  end
end
