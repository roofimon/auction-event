require_relative "shared"
require_relative "result"

module Basic4
  Product = Data.define(
    :id, :seller_id, :title, :description, :category,
    :starting_price_cents, :duration_days, :images, :status,
    :started_at, :ends_at, :ended_at,
    :current_bid_cents, :bid_count, :highest_bidder_id,
    :created_at, :updated_at
  )
end

# Reopen Basic4::Product to attach constants and the factory directly to the
# class — same reasoning as Basic4::User: constants defined inside a
# `Data.define do ... end` block leak to the lexical scope, not the class.
class Basic4::Product
  CATEGORIES      = %w[electronics collectibles fashion home toys other].freeze
  STATUSES        = %w[draft live ended].freeze
  DURATION_DAYS   = (1..30)
  MIN_PRICE_CENTS = 1
  MAX_TITLE       = 120
  MAX_IMAGES      = 3
  SECONDS_PER_DAY = 86_400

  # Builds a new auction listing, validating its fields. Returns a
  # Basic4::Result wrapping the Product (Success) or a field error (Failure).
  def self.create(id:, seller_id:, title:, description:, category:, starting_price_cents:, duration_days:, images: [], at:)
    validate(
      title: title, description: description, category: category,
      starting_price_cents: starting_price_cents, duration_days: duration_days, images: images
    ).map do |v|
      new(
        id:                   id,
        seller_id:            seller_id,
        title:                v[:title],
        description:          v[:description],
        category:             v[:category],
        starting_price_cents: v[:starting_price_cents],
        duration_days:        v[:duration_days],
        images:               v[:images],
        status:               "draft",
        started_at:           nil,
        ends_at:              nil,
        ended_at:             nil,
        current_bid_cents:    nil,
        bid_count:            0,
        highest_bidder_id:    nil,
        created_at:           at,
        updated_at:           at
      )
    end
  end

  # Folds a bid (recorded and validated by the bidding service) into this
  # product's denormalized read-model. Driven by the BidPlaced event — there's
  # no validation here; bidding is the authority on bid rules.
  def apply_bid(amount_cents:, bidder_id:, bid_count:, at:)
    with(
      current_bid_cents: amount_cents,
      highest_bidder_id: bidder_id,
      bid_count:         bid_count,
      updated_at:        at
    )
  end

  # Seller manually starts the auction: draft -> live, recording the clock.
  # ends_at is informational (no automatic close yet).
  def start(at:)
    return Basic4::Result.failure(:status, "auction already started") unless status == "draft"
    Basic4::Result.success(with(
      status:     "live",
      started_at: at,
      ends_at:    at + (duration_days * SECONDS_PER_DAY),
      updated_at: at
    ))
  end

  # Seller manually ends the auction: live -> ended. The outcome (winner / sold
  # price) is derived from the existing highest bid; no settlement here.
  def stop(at:)
    return Basic4::Result.failure(:status, "only live auctions can be stopped") unless status == "live"
    Basic4::Result.success(with(status: "ended", ended_at: at, updated_at: at))
  end

  # Applies an edit to an existing listing. Same validation as create; preserves
  # identity (id/seller_id/status/created_at) and bumps updated_at.
  def update_details(title:, description:, category:, starting_price_cents:, duration_days:, images:, at:)
    return Basic4::Result.failure(:status, "only draft auctions can be edited") unless status == "draft"
    self.class.validate(
      title: title, description: description, category: category,
      starting_price_cents: starting_price_cents, duration_days: duration_days, images: images
    ).map do |v|
      with(
        title:                v[:title],
        description:          v[:description],
        category:             v[:category],
        starting_price_cents: v[:starting_price_cents],
        duration_days:        v[:duration_days],
        images:               v[:images],
        updated_at:           at
      )
    end
  end

  # Normalizes and validates the editable fields shared by create/update.
  # Returns Result.success(normalized Hash) or Result.failure(field, message).
  def self.validate(title:, description:, category:, starting_price_cents:, duration_days:, images:)
    title       = title.to_s.strip
    description = description.to_s.strip
    category    = category.to_s.strip.downcase
    images      = Array(images)

    return Basic4::Result.failure(:title, "title required") if title.empty?
    return Basic4::Result.failure(:title, "title must be #{MAX_TITLE} chars or fewer") if title.length > MAX_TITLE
    return Basic4::Result.failure(:description, "description required") if description.empty?
    return Basic4::Result.failure(:category, "invalid category") unless CATEGORIES.include?(category)

    unless starting_price_cents.is_a?(Integer) && starting_price_cents >= MIN_PRICE_CENTS
      return Basic4::Result.failure(:starting_price_cents, "starting price must be a positive amount")
    end

    unless duration_days.is_a?(Integer) && DURATION_DAYS.cover?(duration_days)
      return Basic4::Result.failure(:duration_days, "duration must be between #{DURATION_DAYS.min} and #{DURATION_DAYS.max} days")
    end

    return Basic4::Result.failure(:images, "at most #{MAX_IMAGES} images allowed") if images.length > MAX_IMAGES
    unless images.all? { |url| url.is_a?(String) && !url.strip.empty? }
      return Basic4::Result.failure(:images, "invalid image")
    end

    Basic4::Result.success(
      title: title, description: description, category: category,
      starting_price_cents: starting_price_cents, duration_days: duration_days,
      images: images
    )
  end
end
