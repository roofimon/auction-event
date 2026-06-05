require_relative "../shared"

# Read-only view of a product, owned by the product-auction service. Bidding
# needs just enough to validate a bid before recording it.
#
# Required module methods on adapters:
#   find(product_id) -> Hash | nil
#     Hash keys: "status", "seller_id", "starting_price_cents"
module Basic4::Ports::ProductReader
end
