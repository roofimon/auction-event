Gem::Specification.new do |spec|
  spec.name        = "basic4_kernel"
  spec.version     = "0.1.0"
  spec.authors     = ["Basic4"]
  spec.summary     = "Cross-cutting kernel (Result, JWT, events, HTTP) shared by Basic4 services"
  spec.files       = Dir["lib/**/*.rb"]
  spec.require_paths = ["lib"]
  spec.required_ruby_version = ">= 3.2"
end
