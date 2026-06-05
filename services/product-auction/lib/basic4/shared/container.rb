require_relative "shared"
require_relative "infrastructure/mongo_product_repository"
require_relative "infrastructure/http_bids_reader"
require_relative "infrastructure/secure_random_token_generator"
require_relative "infrastructure/system_clock"
require_relative "infrastructure/minio_object_storage"

# Composition root for the product-auction service — products + storage. Bids
# are read from the bidding service (bids_reader); no bids store here.
module Basic4::Container
  I = Basic4::Infrastructure

  def self.production
    @production ||= {
      product_repository: I::MongoProductRepository,
      bids_reader:        I::HttpBidsReader,
      tokens:             I::SecureRandomTokenGenerator,
      clock:              I::SystemClock,
      object_storage:     I::MinioObjectStorage
    }.freeze
  end
end
