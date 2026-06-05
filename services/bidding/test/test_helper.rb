ENV["RACK_ENV"] = "test"
ENV["MONGO_DB"] = "basic4_bidding_test"

require "minitest/autorun"
require "rack/test"
require_relative "../app"

module TestHelper
  include Rack::Test::Methods

  def app
    Basic4::BiddingApp
  end

  def setup
    Basic4::DB.bids.drop
    Basic4::DB.ensure_indexes!
  rescue Mongo::Error
    skip "MongoDB not available"
  end

  def post_json(path, payload = {})
    post path, payload.to_json, "CONTENT_TYPE" => "application/json"
  end

  # Gateway-forwarded identity.
  def auth_as(id:, name: "Ada")
    header "X-User-Id",   id
    header "X-User-Name", name
  end

  def signout!
    header "X-User-Id", nil
    header "X-User-Name", nil
  end

  # Stub the product-auction read so tests don't make real HTTP calls. Pass the
  # product attributes a lookup should return (or nil for "not found").
  def stub_product(product_id, status: "live", seller_id: "seller-1", starting_price_cents: 4500)
    attrs = product_id.nil? ? nil : {
      "status" => status, "seller_id" => seller_id, "starting_price_cents" => starting_price_cents
    }
    Basic4::Infrastructure::HttpProductReader.define_singleton_method(:find) do |pid|
      pid == product_id ? attrs : nil
    end
  end
end
