require_relative "shared"
require_relative "infrastructure/mongo_product_repository"
require_relative "infrastructure/mongo_bid_repository"
require_relative "infrastructure/secure_random_token_generator"
require_relative "infrastructure/system_clock"
require_relative "infrastructure/minio_object_storage"

# Composition root for the auction context — products, bids, storage. No users.
module Basic4::Container
  I = Basic4::Infrastructure

  def self.production
    @production ||= {
      product_repository: I::MongoProductRepository,
      bid_repository:     I::MongoBidRepository,
      tokens:             I::SecureRandomTokenGenerator,
      clock:              I::SystemClock,
      object_storage:     I::MinioObjectStorage
    }.freeze
  end
end
