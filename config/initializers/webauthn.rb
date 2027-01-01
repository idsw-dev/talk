webauthn_origin = ENV["WEBAUTHN_ORIGIN"].presence
if webauthn_origin.blank?
  if Rails.env.production? && ENV["SECRET_KEY_BASE_DUMMY"].blank?
    raise KeyError, "WEBAUTHN_ORIGIN is required in production"
  end

  webauthn_origin = if Rails.env.production?
    "https://assets.invalid"
  elsif Rails.env.test?
    "http://www.example.com"
  else
    "http://localhost:3000"
  end
end

WebAuthn.configure do |config|
  config.allowed_origins = [ webauthn_origin ]
  config.rp_name = ENV.fetch("WEBAUTHN_RP_NAME", "IDSW Talks")
  config.rp_id = ENV["WEBAUTHN_RP_ID"] if ENV["WEBAUTHN_RP_ID"].present?
  config.credential_options_timeout = 300_000
end
