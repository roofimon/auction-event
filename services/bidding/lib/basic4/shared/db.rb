require "mongo"
require_relative "shared"

# Bidding owns the bids store (its own database).
module Basic4::DB
  Mongo::Logger.logger.level = Logger::WARN

  def self.client
    @client ||= Mongo::Client.new(
      ENV.fetch("MONGO_URL", "mongodb://localhost:27017"),
      database: ENV.fetch("MONGO_DB", "basic4_bidding")
    )
  end

  def self.bids
    client[:bids]
  end

  def self.ensure_indexes!
    bids.indexes.create_one({ product_id: 1, created_at: -1 })
  end
end
