require_relative "../../shared/shared"
require_relative "../../shared/product"
require_relative "../../shared/ports/product_repository"
require_relative "../../shared/ports/bids_reader"
require_relative "../../shared/container"

module Basic4::ProductAuction::Application::ShowAuction
  module_function

  # Public read of a single auction plus its bid history. The product is local;
  # the (already-presented) bids are composed from the bidding service. Returns
  # { product:, bids: } or nil when the product doesn't exist.
  def call(product_id, viewer_id: nil, container: Basic4::Container.production)
    product_repo, bids_reader = container.values_at(:product_repository, :bids_reader)

    product = product_repo.find_by_id(product_id)
    return nil unless product

    { product: product, bids: bids_reader.bids_for(product_id, viewer_id: viewer_id) }
  end
end
