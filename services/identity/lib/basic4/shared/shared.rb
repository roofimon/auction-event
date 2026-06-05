# Identity service namespace index. Identity owns the full user lifecycle:
# the shared kernel (Ports/Infrastructure) plus every user sub-domain.
module Basic4
  module Ports;          end
  module Infrastructure; end

  module CheckExisting
    module Application
      module Inputs; end
    end
  end

  module Register
    module Application
      module Inputs; end
    end
  end

  module VerifyToken
    module Application; end
  end

  module CreditScoring
    module Domain;      end
    module Application
      module Inputs; end
    end
  end

  module BuyerOnboarding
    module Application
      module Inputs; end
    end
  end

  module Identity
    module Application
      module Inputs; end
    end
  end
end
