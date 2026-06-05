require "securerandom"
require_relative "../../shared/shared"
require_relative "../../shared/result"
require_relative "../../shared/bid"
require_relative "../../shared/ports/bid_repository"
require_relative "../../shared/ports/product_reader"
require_relative "../../shared/container"

module Basic4::Bidding::Application::PlaceBid
  module_function

  # Records a bid. Bidding owns the bid rules now: it fetches just enough product
  # state from product-auction to validate, and reads the current high / count
  # from its own store (the authoritative source). On success it returns the new
  # bid and count; the route emits BidPlaced and product-auction's subscriber
  # updates the product's denormalized fields (eventual consistency).
  def call(bidder_id, bidder_name, product_id, amount_cents, container: Basic4::Container.production)
    bid_repo, clock, product_reader = container.values_at(:bid_repository, :clock, :product_reader)

    product = product_reader.find(product_id)
    return Basic4::Result.failure(:product, "listing not found") unless product

    amount = coerce_int(amount_cents)
    guard  = validate(product, bidder_id, amount, bid_repo.highest_for(product_id))
    return guard if guard

    bid = Basic4::Bid.new(
      id:           SecureRandom.uuid,
      product_id:   product_id,
      bidder_id:    bidder_id,
      bidder_name:  bidder_name.to_s.empty? ? "Unknown" : bidder_name,
      amount_cents: amount,
      created_at:   clock.now
    )
    bid_repo.add(bid)
    Basic4::Result.success(bid: bid, bid_count: bid_repo.count_for(product_id))
  end

  # Returns a Failure if the bid is invalid, or nil when it's good. Mirrors the
  # rules that lived in Basic4::Product#place_bid.
  def validate(product, bidder_id, amount, current_high)
    unless product["status"] == "live"
      return Basic4::Result.failure(:status, "auction is not live")
    end
    if bidder_id == product["seller_id"]
      return Basic4::Result.failure(:bidder, "cannot bid on your own auction")
    end
    unless amount.is_a?(Integer) && amount.positive?
      return Basic4::Result.failure(:amount_cents, "invalid bid amount")
    end
    if current_high
      return Basic4::Result.failure(:amount_cents, "bid must exceed the current bid") if amount <= current_high
    elsif amount < product["starting_price_cents"].to_i
      return Basic4::Result.failure(:amount_cents, "bid must be at least the starting price")
    end
    nil
  end

  def coerce_int(value)
    return value if value.is_a?(Integer)
    Integer(value.to_s, exception: false)
  end
end
