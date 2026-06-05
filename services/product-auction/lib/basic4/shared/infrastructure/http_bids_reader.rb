require "net/http"
require "uri"
require "json"
require_relative "../shared"
require_relative "../ports/bids_reader"

# Fetches a product's bid history from the bidding service's internal API
# (GET /internal/products/:id/bids?viewer=...). Returns [] on any failure so a
# detail view still renders (just without history) if bidding is down.
module Basic4::Infrastructure::HttpBidsReader
  module_function

  def bids_for(product_id, viewer_id: nil)
    base  = ENV.fetch("BIDDING_URL", "http://localhost:4003")
    query = viewer_id ? "?viewer=#{URI.encode_www_form_component(viewer_id)}" : ""
    uri   = URI.join(base, "/internal/products/#{product_id}/bids#{query}")
    res   = Net::HTTP.get_response(uri)
    return [] unless res.is_a?(Net::HTTPSuccess)
    JSON.parse(res.body)["bids"] || []
  rescue StandardError => e
    warn "[product-auction] bids lookup failed: #{e.message}"
    []
  end
end
