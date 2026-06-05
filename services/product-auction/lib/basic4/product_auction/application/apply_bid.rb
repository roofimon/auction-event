require_relative "../../shared/shared"
require_relative "../../shared/product"
require_relative "../../shared/ports/product_repository"
require_relative "../../shared/container"

module Basic4::ProductAuction::Application::ApplyBid
  module_function

  # Updates a product's denormalized current bid from a BidPlaced event. A no-op
  # if the product is unknown. Idempotency isn't critical here (last write wins
  # on the highest bid), so this stays deliberately simple.
  def call(product_id, amount_cents, bidder_id, bid_count, container: Basic4::Container.production)
    repo, clock = container.values_at(:product_repository, :clock)
    product = repo.find_by_id(product_id)
    return unless product

    repo.store(product.apply_bid(
      amount_cents: amount_cents,
      bidder_id:    bidder_id,
      bid_count:    bid_count,
      at:           clock.now
    ))
    nil
  end
end
