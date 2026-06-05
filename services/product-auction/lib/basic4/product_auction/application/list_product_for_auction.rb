require_relative "../../shared/shared"
require_relative "../../shared/result"
require_relative "../../shared/product"
require_relative "../../shared/ports/product_repository"
require_relative "../../shared/container"
require_relative "inputs"

module Basic4::ProductAuction::Application::ListProductForAuction
  module_function

  def call(seller_id, input, container: Basic4::Container.production)
    repo, tokens, clock = container.values_at(:product_repository, :tokens, :clock)

    i = Basic4::ProductAuction::Application::Normalize.call(input)
    Basic4::Product.create(
      id:                   tokens.product_id,
      seller_id:            seller_id,
      title:                i.title,
      description:          i.description,
      category:             i.category,
      starting_price_cents: i.starting_price_cents,
      duration_days:        i.duration_days,
      images:               i.images,
      at:                   clock.now
    ).tap_ok { |product| repo.store(product) }
  end
end
