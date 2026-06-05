ENV["RACK_ENV"] = "test"
ENV["MONGO_DB"] = "basic4_onboarding_test"

require "minitest/autorun"
require "rack/test"
require_relative "../app"

# The auction context owns no users — identity arrives as gateway-forwarded
# X-User-* headers. So these helpers don't onboard through HTTP (that's the
# Identity service's job, tested there); they synthesize an identity and set
# the headers the gateway would. Identity is keyed by email so "switching back"
# to a user reproduces the same id/role.
module TestHelper
  include Rack::Test::Methods

  def app
    Basic4::OnboardingApp
  end

  def setup
    Basic4::DB.products.drop
    Basic4::DB.bids.drop
    Basic4::DB.ensure_indexes!
  rescue Mongo::Error
    skip "MongoDB not available"
  end

  def post_json(path, payload = {})
    post path, payload.to_json, "CONTENT_TYPE" => "application/json"
  end

  def patch_json(path, payload = {})
    patch path, payload.to_json, "CONTENT_TYPE" => "application/json"
  end

  def put_json(path, payload = {})
    put path, payload.to_json, "CONTENT_TYPE" => "application/json"
  end

  # Sets the trusted identity headers the gateway would forward from the JWT.
  def auth_as(user)
    header "X-User-Id",   user["id"]
    header "X-User-Role", user["role"]
    header "X-User-Step", user["step"]
    header "X-User-Name", user["name"]
    user
  end

  def signout!
    %w[X-User-Id X-User-Role X-User-Step X-User-Name].each { |h| header h, nil }
  end

  def identity(email, role:, step: "done", name: "Ada")
    @identities ||= {}
    @identities[email] = { "id" => email, "role" => role, "step" => step, "name" => name }
  end

  # Synthesize-and-authenticate helpers mirroring the old onboarding flow's
  # end states. They make no HTTP calls and touch no users store.
  def signup!(email: "ada@example.com", name: "Ada", **)
    auth_as(identity(email, role: "buyer", step: "verify_email", name: name))
  end

  def complete_onboarding!(email: "ada@example.com", name: "Ada", **)
    auth_as(identity(email, role: "buyer", step: "done", name: name))
  end

  def complete_seller_onboarding!(email: "ada@example.com", name: "Ada", **)
    auth_as(identity(email, role: "seller", step: "done", name: name))
  end

  def sign_in_admin!(email: "admin@example.com", name: "Admin", **)
    auth_as(identity(email, role: "admin", step: "done", name: name))
  end

  # "Switch back" to a previously-synthesized identity (by email).
  def login!(email:, **)
    auth_as(@identities.fetch(email))
  end
end
