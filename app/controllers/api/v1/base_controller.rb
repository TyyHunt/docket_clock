module Api
  module V1
    class BaseController < ActionController::API
      include ActionController::HttpAuthentication::Token::ControllerMethods

      RATE_LIMIT_STORE = ActiveSupport::Cache::MemoryStore.new
      BadParameter = Class.new(StandardError)

      before_action :authenticate
      rate_limit to: 120, within: 1.minute, by: -> { @api_token.id }, scope: "api/v1", store: RATE_LIMIT_STORE, with: -> { render_problem(429, retry_after: 60) }

      rescue_from ActiveRecord::RecordNotFound, with: -> { render_problem(404) }
      rescue_from BadParameter, with: ->(error) { render_problem(422, detail: error.message) }

      def not_found
        render_problem(404)
      end

      private

      def authenticate
        @api_token = authenticate_with_http_token { |secret| ApiToken.authenticate(secret) }
        return @api_token.update_columns(last_used_at: Dockets::Clock.now) if @api_token

        response.headers["WWW-Authenticate"] = 'Bearer realm="api"'
        render_problem(401)
      end

      def integer_param(name, default:, range:)
        value = Integer((params[name].presence || default).to_s, 10, exception: false)
        raise BadParameter, "#{name} must be an integer in #{range}" unless value && range.cover?(value)

        value
      end

      def choice_param(name, choices)
        value = params[name].presence
        raise BadParameter, "#{name} must be one of #{choices.join(", ")}" if value && !choices.include?(value)

        value
      end

      def render_problem(status, detail: nil, retry_after: nil)
        response.headers["Retry-After"] = retry_after.to_s if retry_after
        body = { type: "about:blank", title: Rack::Utils::HTTP_STATUS_CODES.fetch(status), status: status, detail: detail }.compact
        render json: body, status: status, content_type: "application/problem+json"
      end
    end
  end
end
