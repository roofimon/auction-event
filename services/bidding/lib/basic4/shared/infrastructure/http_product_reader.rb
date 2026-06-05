require "net/http"
require "uri"
require "json"
require_relative "../shared"
require_relative "../ports/product_reader"

# Reads product state from the product-auction service's internal API
# (GET /internal/products/:id). Returns the parsed Hash, or nil on 404 /
# unreachable so the caller can fail the bid cleanly.
module Basic4::Infrastructure::HttpProductReader
  module_function

  def find(product_id)
    base = ENV.fetch("PRODUCT_AUCTION_URL", "http://localhost:4567")
    uri  = URI.join(base, "/internal/products/#{product_id}")
    res  = Net::HTTP.get_response(uri)
    return nil unless res.is_a?(Net::HTTPSuccess)
    JSON.parse(res.body)["product"]
  rescue StandardError => e
    warn "[bidding] product lookup failed: #{e.message}"
    nil
  end
end
