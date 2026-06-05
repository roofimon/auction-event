# Auction service namespace index. The monolith is the auction context now:
# the shared kernel (Ports/Infrastructure) and the ProductAuction sub-domain.
module Basic4
  module Ports;          end
  module Infrastructure; end

  module ProductAuction
    module Application
      module Inputs; end
    end
  end
end
