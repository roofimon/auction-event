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

    post "/api/products/:id/bid" do
      require_user!
      body = json_body
      result = Basic4::ProductAuction::Application::PlaceBid.call(
        user_id, user_name, params["id"], body["amount_cents"]
      )
      respond_with(result) do |product|
        emit("BidPlaced", productId: product.id, bidderId: user_id, amountCents: product.current_bid_cents)
        json product: PresentProduct.call(product)
      end
    end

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

    # Public single-auction detail + full bid history. Declared AFTER
    # "/api/products/mine" so the :id wildcard doesn't swallow that path.
    get "/api/products/:id" do
      found = Basic4::ProductAuction::Application::ShowAuction.call(params["id"])
      halt 404, json(error: "not found") unless found
      json product: PresentProduct.call(found[:product]),
           bids:    found[:bids].map { |bid| PresentBid.call(bid, viewer_id: user_id) }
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
