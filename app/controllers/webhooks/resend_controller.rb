module Webhooks
  class ResendController < ActionController::Base
    skip_forgery_protection

    def create
      return head :service_unavailable if ENV["RESEND_WEBHOOK_SECRET"].blank?
      return head :content_too_large if request.content_length.to_i > 1.megabyte
      body = request.raw_post
      return head :content_too_large if body.bytesize > 1.megabyte

      ResendWebhookVerifier.verify!(body: body, headers: request.headers)
      payload = JSON.parse(body)
      raise ArgumentError, "Invalid webhook payload" unless payload.is_a?(Hash)
      if payload["type"] == "email.received"
        IncomingEmailIngestion.receive!(payload.fetch("data"), webhook_id: request.headers["svix-id"])
      end
      head :ok
    rescue ResendWebhookVerifier::InvalidSignature
      head :unauthorized
    rescue JSON::ParserError, KeyError, ArgumentError, TypeError
      head :bad_request
    end
  end
end
