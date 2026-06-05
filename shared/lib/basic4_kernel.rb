# basic4_kernel — cross-cutting types shared by every Basic4 microservice.
#
# Deliberately tiny: it carries only things that must be identical across
# services (the Result type now; JWT/event-bus/HTTP helpers as later phases
# land). Domain aggregates and presenters are NOT here — each belongs to its
# owning service.
require_relative "basic4_kernel/result"
require_relative "basic4_kernel/jwt"
