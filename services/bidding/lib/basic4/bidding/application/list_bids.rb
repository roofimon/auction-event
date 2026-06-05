require_relative "../../shared/shared"
require_relative "../../shared/bid"
require_relative "../../shared/bid_presenter"
require_relative "../../shared/ports/bid_repository"
require_relative "../../shared/container"

module Basic4::Bidding::Application::ListBids
  module_function

  # A product's bid history (newest-first), presented for `viewer_id` (so the
  # viewer's own bids read "You"). Backs product-auction's detail composition.
  def call(product_id, viewer_id: nil, container: Basic4::Container.production)
    container[:bid_repository]
      .find_by_product(product_id)
      .map { |bid| Basic4::BidPresenter.call(bid, viewer_id: viewer_id) }
  end
end
