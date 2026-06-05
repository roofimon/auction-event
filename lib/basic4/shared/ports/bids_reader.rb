require_relative "../shared"

# Read-only view of an auction's bid history, owned by the bidding service.
# product-auction uses it to compose the auction-detail response.
#
# Required module methods on adapters:
#   bids_for(product_id, viewer_id:) -> Array<Hash>  (presented bids, newest-first)
module Basic4::Ports::BidsReader
end
