# Identity service namespace index. Trimmed to what this service owns: the
# shared kernel (Ports/Infrastructure) and the Identity sub-domain.
module Basic4
  module Ports;          end
  module Infrastructure; end

  module Identity
    module Application
      module Inputs; end
    end
  end
end
