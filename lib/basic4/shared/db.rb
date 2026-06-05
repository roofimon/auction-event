require "mongo"
require_relative "shared"

module Basic4::DB
  Mongo::Logger.logger.level = Logger::WARN

  def self.client
    @client ||= Mongo::Client.new(
      ENV.fetch("MONGO_URL", "mongodb://localhost:27017"),
      database: ENV.fetch("MONGO_DB", "basic4_onboarding")
    )
  end

  def self.products
    client[:products]
  end

  def self.bids
    client[:bids]
  end

  def self.ensure_indexes!
    products.indexes.create_one({ seller_id: 1 })
    bids.indexes.create_one({ product_id: 1, created_at: -1 })
  end
end
