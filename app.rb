require "sinatra/base"
require "sinatra/json"
require "json"
require "dotenv/load" if File.exist?(File.expand_path("../.env", __FILE__))

# The product-auction service. It owns products only — bids are the bidding
# service's; users are Identity's. Identity arrives as gateway-forwarded
# X-User-* headers. Bid history is composed from bidding over HTTP, and the
# product's denormalized current bid is updated from BidPlaced events.

require_relative "shared/lib/basic4_kernel/events"

require_relative "lib/basic4/shared/shared"
require_relative "lib/basic4/shared/db"
require_relative "lib/basic4/shared/result"
require_relative "lib/basic4/shared/product"
require_relative "lib/basic4/shared/product_presenter"
require_relative "lib/basic4/shared/ports/product_repository"
require_relative "lib/basic4/shared/ports/bids_reader"
require_relative "lib/basic4/shared/ports/object_storage"
require_relative "lib/basic4/shared/container"

require_relative "lib/basic4/product_auction/application/inputs"
require_relative "lib/basic4/product_auction/application/list_product_for_auction"
require_relative "lib/basic4/product_auction/application/list_my_auctions"
require_relative "lib/basic4/product_auction/application/browse_products"
require_relative "lib/basic4/product_auction/application/list_closed_auctions"
require_relative "lib/basic4/product_auction/application/update_auction"
require_relative "lib/basic4/product_auction/application/start_auction"
require_relative "lib/basic4/product_auction/application/stop_auction"
require_relative "lib/basic4/product_auction/application/apply_bid"
require_relative "lib/basic4/product_auction/application/show_auction"
require_relative "lib/basic4/product_auction/application/upload_image"
require_relative "lib/bid_subscriber"

module Basic4
  class OnboardingApp < Sinatra::Base
    set :root, File.expand_path("..", __FILE__)
    set :public_folder, File.expand_path("../public", __FILE__)
    set :views, File.expand_path("../views", __FILE__)
    # Internal service behind the gateway — accept any Host (service-to-service
    # callers use the container name, which Sinatra's host check would reject).
    set :host_authorization, permitted_hosts: []

    PresentProduct = Basic4::ProductPresenter

    configure :production, :development do
      begin
        Basic4::DB.ensure_indexes!
      rescue Mongo::Error => e
        warn "[basic4] could not create indexes: #{e.message}"
      end

      begin
        Basic4::Container.production[:object_storage].ensure_bucket!
      rescue => e
        warn "[basic4] could not reach object storage (MinIO): #{e.message}"
      end

      # Start consuming BidPlaced to keep the product read-model current.
      Basic4::BidSubscriber.start
    end

    # In development, make the browser revalidate static assets (JS/CSS) instead
    # of serving a heuristically-cached copy — otherwise front-end edits don't
    # show on a plain refresh. Sinatra still sends Last-Modified, so unchanged
    # files come back as cheap 304s. Production keeps its default caching.
    configure :development do
      set :static_cache_control, [:no_cache]
    end

    helpers do
      def json_body
        @json_body ||= JSON.parse(request.body.read)
      rescue JSON::ParserError
        halt 400, json(error: "invalid JSON")
      end

      # Identity is established by the gateway, which validates the JWT and
      # forwards these trusted headers. The auction context owns no users — it
      # reads identity (incl. the display name for bid history) from the claims.
      def user_id   = request.env["HTTP_X_USER_ID"]
      def user_role = request.env["HTTP_X_USER_ROLE"]
      def user_step = request.env["HTTP_X_USER_STEP"]
      def user_name = request.env["HTTP_X_USER_NAME"]

      def require_user!
        halt 401, json(error: "not signed in") unless user_id
      end

      def require_seller!
        require_user!
        halt 403, json(error: "become a seller first") unless user_role == "seller"
      end

      def require_admin!
        require_user!
        halt 403, json(error: "admins only") unless user_role == "admin"
      end

      # Fire-and-forget domain event onto the bus (no-op without a broker).
      def emit(name, payload = {})
        Basic4::Events.publish(name, payload)
      end

      def product_input(body)
        Basic4::ProductAuction::Application::Inputs::ListProduct.new(
          title:                body["title"],
          description:          body["description"],
          category:             body["category"],
          starting_price_cents: body["starting_price_cents"],
          duration_days:        body["duration_days"],
          images:               body["images"]
        )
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

if Basic4::OnboardingApp.app_file == $PROGRAM_NAME
  Basic4::OnboardingApp.run!
end
