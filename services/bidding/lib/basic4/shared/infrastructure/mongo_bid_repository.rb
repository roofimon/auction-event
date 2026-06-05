require_relative "../shared"
require_relative "../db"
require_relative "../bid"
require_relative "../ports/bid_repository"

module Basic4::Infrastructure::MongoBidRepository
  def self.add(bid)
    Basic4::DB.bids.insert_one(serialize(bid))
    nil
  end

  def self.find_by_product(product_id)
    Basic4::DB.bids.find(product_id: product_id).sort(created_at: -1).map { |doc| hydrate(doc) }
  end

  # Highest bid amount for a product, or nil when there are none. Bidding is the
  # authoritative source for "the current bid", so its rules read from here.
  def self.highest_for(product_id)
    doc = Basic4::DB.bids.find(product_id: product_id).sort(amount_cents: -1).limit(1).first
    doc && doc["amount_cents"]
  end

  def self.count_for(product_id)
    Basic4::DB.bids.count_documents(product_id: product_id)
  end

  def self.hydrate(doc)
    Basic4::Bid.new(
      id:           doc["_id"],
      product_id:   doc["product_id"],
      bidder_id:    doc["bidder_id"],
      bidder_name:  doc["bidder_name"],
      amount_cents: doc["amount_cents"],
      created_at:   doc["created_at"]
    )
  end

  def self.serialize(bid)
    {
      "_id"          => bid.id,
      "product_id"   => bid.product_id,
      "bidder_id"    => bid.bidder_id,
      "bidder_name"  => bid.bidder_name,
      "amount_cents" => bid.amount_cents,
      "created_at"   => bid.created_at
    }
  end
end
