require_relative "test_helper"

class TestBidding < Minitest::Test
  include TestHelper

  PID = "prod-1"

  def test_first_bid_at_or_above_starting_price_is_accepted
    stub_product(PID, starting_price_cents: 4500, seller_id: "seller-1")
    auth_as(id: "buyer-1", name: "Bea")
    post_json "/api/products/#{PID}/bid", amount_cents: 4500
    assert_equal 200, last_response.status
    bid = JSON.parse(last_response.body)["bid"]
    assert_equal 4500, bid["amount_cents"]
    assert_equal "You", bid["bidder"] # the bidder views their own bid
  end

  def test_first_bid_below_starting_price_rejected
    stub_product(PID, starting_price_cents: 4500)
    auth_as(id: "buyer-1")
    post_json "/api/products/#{PID}/bid", amount_cents: 4000
    assert_equal 422, last_response.status
    assert_equal "amount_cents", JSON.parse(last_response.body)["field"]
  end

  def test_later_bid_must_exceed_current
    stub_product(PID, starting_price_cents: 4500)
    auth_as(id: "buyer-1")
    post_json "/api/products/#{PID}/bid", amount_cents: 5000
    post_json "/api/products/#{PID}/bid", amount_cents: 5000 # not higher
    assert_equal 422, last_response.status
    assert_equal "amount_cents", JSON.parse(last_response.body)["field"]

    post_json "/api/products/#{PID}/bid", amount_cents: 5001
    assert_equal 200, last_response.status
  end

  def test_seller_cannot_bid_on_own_auction
    stub_product(PID, seller_id: "seller-1")
    auth_as(id: "seller-1")
    post_json "/api/products/#{PID}/bid", amount_cents: 9000
    assert_equal 422, last_response.status
    assert_equal "bidder", JSON.parse(last_response.body)["field"]
  end

  def test_cannot_bid_on_a_non_live_auction
    stub_product(PID, status: "ended")
    auth_as(id: "buyer-1")
    post_json "/api/products/#{PID}/bid", amount_cents: 9000
    assert_equal 422, last_response.status
    assert_equal "status", JSON.parse(last_response.body)["field"]
  end

  def test_bid_on_unknown_product_rejected
    stub_product(PID) # only PID is known
    auth_as(id: "buyer-1")
    post_json "/api/products/does-not-exist/bid", amount_cents: 9000
    assert_equal 422, last_response.status
    assert_equal "product", JSON.parse(last_response.body)["field"]
  end

  def test_bid_requires_identity
    stub_product(PID)
    signout!
    post_json "/api/products/#{PID}/bid", amount_cents: 9000
    assert_equal 401, last_response.status
  end

  # ── internal: bid history ────────────────────────────────────────

  def test_internal_bids_listed_newest_first_with_viewer_labelling
    stub_product(PID)
    auth_as(id: "buyer-1", name: "Bea")
    post_json "/api/products/#{PID}/bid", amount_cents: 5000
    post_json "/api/products/#{PID}/bid", amount_cents: 6000

    get "/internal/products/#{PID}/bids?viewer=buyer-1"
    assert_equal 200, last_response.status
    bids = JSON.parse(last_response.body)["bids"]
    assert_equal 2, bids.length
    assert_equal 6000, bids.first["amount_cents"] # newest-first
    assert_equal "You", bids.first["bidder"]      # viewer's own bid

    get "/internal/products/#{PID}/bids?viewer=someone-else"
    assert_equal "Bea", JSON.parse(last_response.body)["bids"].first["bidder"]
  end
end
