require "sinatra/base"
require "sinatra/json"
require "json"
require "dotenv/load" if File.exist?(File.expand_path("../.env", __FILE__))

require_relative "lib/events"
require_relative "lib/basic4/shared/shared"
require_relative "lib/basic4/shared/db"
require_relative "lib/basic4/shared/result"
require_relative "lib/basic4/shared/bid"
require_relative "lib/basic4/shared/bid_presenter"
require_relative "lib/basic4/shared/ports/bid_repository"
require_relative "lib/basic4/shared/ports/product_reader"
require_relative "lib/basic4/shared/container"
require_relative "lib/basic4/bidding/application/place_bid"
require_relative "lib/basic4/bidding/application/list_bids"

module Basic4
  # Bidding service — owns the bids store and the bid rules. Validates against a
  # read of product state (HTTP to product-auction) and publishes BidPlaced.
  class BiddingApp < Sinatra::Base
    set :root, File.expand_path("..", __FILE__)
    # Internal service behind the gateway — accept any Host (service-to-service
    # callers use the container name, which Sinatra's host check would reject).
    set :host_authorization, permitted_hosts: []
    PresentBid = Basic4::BidPresenter

    configure :production, :development do
      begin
        Basic4::DB.ensure_indexes!
      rescue Mongo::Error => e
        warn "[bidding] could not create indexes: #{e.message}"
      end
    end

    helpers do
      def json_body
        @json_body ||= JSON.parse(request.body.read)
      rescue JSON::ParserError
        halt 400, json(error: "invalid JSON")
      end

      def user_id   = request.env["HTTP_X_USER_ID"]
      def user_name = request.env["HTTP_X_USER_NAME"]

      def require_user!
        halt 401, json(error: "not signed in") unless user_id
      end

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

if Basic4::BiddingApp.app_file == $PROGRAM_NAME
  Basic4::BiddingApp.run!
end
