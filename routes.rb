module Basic4
  class OnboardingApp < Sinatra::Base
    # ── system ────────────────────────────────────────────────────
    # HTML pages (/, /app, /browse, /admin) are served by the gateway now;
    # the monolith only answers /api/* behind it.

    get "/api/health" do
      json status: "ok", db: (Basic4::DB.client.database.command(ping: 1).ok? ? "up" : "down")
    rescue => e
      status 503
      json status: "degraded", error: e.message
    end

    # The user lifecycle (check-existing, signup, onboarding, login, profile,
    # password, signout) is the Identity service now — the gateway routes those
    # there. This service is the auction context only.

    # ── public catalog ────────────────────────────────────────────

    get "/api/products" do
      products = Basic4::ProductAuction::Application::BrowseProducts.call
      json products: products.map { |product| PresentProduct.call(product) }
    end

    # Placing a bid is the bidding service's job (the gateway routes it there).

    # ── selling ───────────────────────────────────────────────────

    post "/api/products" do
      require_seller!
      body = json_body
      result = Basic4::ProductAuction::Application::ListProductForAuction.call(
        user_id, product_input(body)
      )
      respond_with(result, success_status: 201) do |product|
        emit("ProductListedForAuction", productId: product.id, sellerId: product.seller_id)
        json product: PresentProduct.call(product)
      end
    end

    put "/api/products/:id" do
      require_seller!
      body = json_body
      result = Basic4::ProductAuction::Application::UpdateAuction.call(
        user_id, params["id"], product_input(body)
      )
      respond_with(result) { |product| json product: PresentProduct.call(product) }
    end

    post "/api/products/:id/start" do
      require_seller!
      result = Basic4::ProductAuction::Application::StartAuction.call(
        user_id, params["id"]
      )
      respond_with(result) do |product|
        emit("AuctionStarted", productId: product.id)
        json product: PresentProduct.call(product)
      end
    end

    post "/api/products/:id/stop" do
      require_seller!
      result = Basic4::ProductAuction::Application::StopAuction.call(
        user_id, params["id"]
      )
      respond_with(result) do |product|
        emit("AuctionStopped", productId: product.id, soldForCents: product.current_bid_cents)
        json product: PresentProduct.call(product)
      end
    end

    post "/api/products/images" do
      require_seller!
      file = params["file"]
      halt 422, json(error: "no file uploaded", field: "image") unless file.is_a?(Hash) && file[:tempfile]
      result = Basic4::ProductAuction::Application::UploadImage.call(
        user_id,
        io:           file[:tempfile],
        content_type: file[:type],
        size:         file[:tempfile].size
      )
      respond_with(result, success_status: 201) { |v| json url: v[:url] }
    end

    get "/api/products/mine" do
      require_seller!
      products = Basic4::ProductAuction::Application::ListMyAuctions.call(user_id)
      json products: products.map { |product| PresentProduct.call(product) }
    end

    # Public single-auction detail. The product is local; bid history is composed
    # from the bidding service (already presented for this viewer). Declared
    # AFTER "/api/products/mine" so the :id wildcard doesn't swallow that path.
    get "/api/products/:id" do
      found = Basic4::ProductAuction::Application::ShowAuction.call(params["id"], viewer_id: user_id)
      halt 404, json(error: "not found") unless found
      json product: PresentProduct.call(found[:product]), bids: found[:bids]
    end

    # Internal: the product state the bidding service needs to validate a bid.
    # Reads the product directly (no bid composition). Not gateway-exposed.
    get "/internal/products/:id" do
      product = Basic4::Container.production[:product_repository].find_by_id(params["id"])
      halt 404, json(error: "not found") unless product
      json product: {
        status:               product.status,
        seller_id:            product.seller_id,
        starting_price_cents: product.starting_price_cents
      }
    end

    # ── admin (back office) ───────────────────────────────────────
    # The /admin console page is served by the gateway; this is its data feed.

    # Admins may see closed auctions only — never drafts or live listings.
    get "/api/admin/auctions" do
      require_admin!
      products = Basic4::ProductAuction::Application::ListClosedAuctions.call
      json products: products.map { |product| PresentProduct.call(product) }
    end

  end
end
