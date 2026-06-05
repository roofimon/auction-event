require "sinatra/base"
require "sinatra/json"
require "json"
require "dotenv/load" if File.exist?(File.expand_path("../.env", __FILE__))

require_relative "lib/jwt"
require_relative "lib/events"
require_relative "lib/basic4/shared/shared"
require_relative "lib/basic4/shared/db"
require_relative "lib/basic4/shared/result"
require_relative "lib/basic4/shared/user"
require_relative "lib/basic4/shared/user_presenter"
require_relative "lib/basic4/shared/ports/user_repository"
require_relative "lib/basic4/shared/container"

require_relative "lib/basic4/identity/application/inputs"
require_relative "lib/basic4/identity/application/authenticate_user"
require_relative "lib/basic4/identity/application/update_profile"
require_relative "lib/basic4/identity/application/request_password_reset"
require_relative "lib/basic4/identity/application/reset_password"

require_relative "lib/basic4/check_existing/application/inputs"
require_relative "lib/basic4/check_existing/application/check_email"

require_relative "lib/basic4/register/application/inputs"
require_relative "lib/basic4/register/application/register_user"

require_relative "lib/basic4/verify_token/application/verify_email_token"
require_relative "lib/basic4/verify_token/application/resend_email_token"

require_relative "lib/basic4/buyer_onboarding/application/inputs"
require_relative "lib/basic4/buyer_onboarding/application/save_shipping_address"

require_relative "lib/basic4/credit_scoring/application/inputs"
require_relative "lib/basic4/credit_scoring/application/compute_credit_score"
require_relative "lib/basic4/credit_scoring/application/start_seller_application"

module Basic4
  # Identity service — the auth authority. Owns the users store, authenticates
  # credentials, and is the issuer of identity JWTs. Behind the gateway, which
  # validates tokens and forwards X-User-* headers for the authenticated routes.
  class IdentityApp < Sinatra::Base
    set :root, File.expand_path("..", __FILE__)
    # Internal service behind the gateway — accept any Host.
    set :host_authorization, permitted_hosts: []

    Present = Basic4::UserPresenter

    configure :production, :development do
      begin
        Basic4::DB.ensure_indexes!
      rescue Mongo::Error => e
        warn "[identity] could not create indexes: #{e.message}"
      end
    end

    helpers do
      def json_body
        @json_body ||= JSON.parse(request.body.read)
      rescue JSON::ParserError
        halt 400, json(error: "invalid JSON")
      end

      # Identity is established by the gateway (validated JWT → trusted headers).
      def user_id = request.env["HTTP_X_USER_ID"]

      def current_user
        uid = user_id
        uid && Basic4::Container.production[:user_repository].find_by_id(uid)
      end

      def require_user!
        halt 401, json(error: "not signed in") unless user_id
      end

      def jwt_secret = ENV.fetch("JWT_SECRET", "dev-insecure-secret-change-me")

      def issue_token(user)
        Basic4::JWT.encode(
          { sub: user.id, role: user.role, step: user.step, email: user.email, name: user.name },
          jwt_secret
        )
      end

      def json_user(user)
        json user: Present.call(user), token: issue_token(user)
      end

      # Fire-and-forget domain event onto the bus (no-op without a broker).
      def emit(name, payload = {})
        Basic4::Events.publish(name, payload)
      end

      def respond_with(result, success_status: 200, failure_status: 422, &on_success)
        case result
        in Basic4::Result::Success(value:)
          status success_status
          on_success.call(value)
        in Basic4::Result::Failure(field:, message:)
          status failure_status
          json error: message, field: field
        end
      end
    end
  end
end

require_relative "routes"

if Basic4::IdentityApp.app_file == $PROGRAM_NAME
  Basic4::IdentityApp.run!
end
