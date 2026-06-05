require_relative "shared"
require_relative "infrastructure/mongo_bid_repository"
require_relative "infrastructure/system_clock"
require_relative "infrastructure/secure_random_token_generator"
require_relative "infrastructure/http_product_reader"

# Composition root for the bidding service — bids store + a read-only view of
# products (over HTTP to product-auction).
module Basic4::Container
  I = Basic4::Infrastructure

  def self.production
    @production ||= {
      bid_repository:  I::MongoBidRepository,
      product_reader:  I::HttpProductReader,
      tokens:          I::SecureRandomTokenGenerator,
      clock:           I::SystemClock
    }.freeze
  end
end
