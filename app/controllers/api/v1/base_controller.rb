module Api
  module V1
    class BaseController < ApplicationController
      before_action :authenticate_api_key
      skip_before_action :verify_authenticity_token, if: :bearer_authentication_requested?

      rescue_from ActiveRecord::RecordNotFound, with: :render_not_found
      rescue_from ActionController::ParameterMissing, with: :render_bad_request

      private

      def require_api_reviewer!
        return render_invalid_api_key if api_key_authentication_failed?
        if api_key_allows?("reviewer")
          return if reviewer_api_role?
          return render_error(:forbidden, "reviewer_access_required", "Reviewer access is required.")
        end
        return render_error(:forbidden, "reviewer_access_required", "Reviewer access is required.") if api_key_authenticated?
        return render_error(:unauthorized, "authentication_required", "Sign in to continue.") unless signed_in?
        return if review_access?

        render_error(:forbidden, "reviewer_access_required", "Reviewer access is required.")
      end

      def reviewer_api_role?
        current_user.role?(:reviewer, current_conference) ||
          current_user.role?(:organizer, current_conference) ||
          current_user.role?(:owner, current_conference)
      end

      def require_api_organizer!
        return render_invalid_api_key if api_key_authentication_failed?
        if api_key_allows?("organizer")
          return if current_user.role?(:owner, current_conference) || current_user.role?(:organizer, current_conference)
          return render_error(:forbidden, "organizer_access_required", "Organizer access is required.")
        end
        return render_error(:forbidden, "organizer_access_required", "Organizer access is required.") if api_key_authenticated?
        return render_error(:unauthorized, "authentication_required", "Sign in to continue.") unless signed_in?
        return if organizer?

        message = if current_user.role?(:owner, current_conference) || current_user.role?(:organizer, current_conference)
          "Passkey verification is required for organizer access."
        else
          "Organizer access is required."
        end
        render_error(:forbidden, "organizer_access_required", message)
      end

      def authenticate_api_key
        return unless bearer_authentication_requested?

        raw_token = request.authorization.to_s.match(/\ABearer\s+(.+)\z/i)&.captures&.first
        @current_api_key = ApiKey.authenticate(raw_token)
        if @current_api_key&.conference == current_conference
          @current_user = @current_api_key.user
          @current_api_key.touch_last_used!
        else
          @current_api_key = nil
          @api_key_authentication_failed = true
        end
      end

      def bearer_authentication_requested?
        request.authorization.to_s.match?(/\ABearer(?:\s|\z)/i)
      end

      def api_key_authenticated?
        @current_api_key.present?
      end

      def api_key_authentication_failed?
        @api_key_authentication_failed || false
      end

      def api_key_allows?(access_level)
        @current_api_key&.access_level == access_level
      end

      def render_invalid_api_key
        render_error(:unauthorized, "invalid_api_key", "The API key is invalid, expired, or revoked.")
      end

      def render_error(status, code, message, details: nil)
        error = { code: code, message: message }
        error[:details] = details if details.present?
        render json: { error: error }, status: status
      end

      def render_not_found
        render_error(:not_found, "not_found", "The requested resource was not found.")
      end

      def render_bad_request(error)
        render_error(:bad_request, "invalid_request", error.message)
      end
    end
  end
end
