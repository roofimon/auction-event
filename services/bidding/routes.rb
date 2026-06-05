module Basic4
  class BiddingApp < Sinatra::Base
    get "/api/health" do
      json status: "ok", role: "bidding",
           db: (Basic4::DB.client.database.command(ping: 1).ok? ? "up" : "down")
    rescue => e
      status 503
      json status: "degraded", error: e.message
    end

    # Place a bid on a live auction. Identity (incl. display name) is forwarded
    # by the gateway. On success, publishes BidPlaced — product-auction's
    # subscriber folds it into the product's denormalized current bid.
    post "/api/products/:id/bid" do
      require_user!
      body = json_body
      result = Basic4::Bidding::Application::PlaceBid.call(
        user_id, user_name, params["id"], body["amount_cents"]
      )
      respond_with(result) do |v|
        bid = v[:bid]
        emit("BidPlaced",
             productId:  bid.product_id,
             bidderId:   bid.bidder_id,
             amountCents: bid.amount_cents,
             bidCount:   v[:bid_count])
        json bid: PresentBid.call(bid, viewer_id: user_id)
      end
    end

    # ── internal API ──────────────────────────────────────────────
    # A product's bid history, presented for the given viewer. Called by
    # product-auction when composing the auction detail. Not gateway-exposed.
    get "/internal/products/:id/bids" do
      bids = Basic4::Bidding::Application::ListBids.call(params["id"], viewer_id: params["viewer"])
      json bids: bids
    end
  end
end
