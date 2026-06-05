ENV["RACK_ENV"] = "test"
ENV["MONGO_DB"] = "basic4_onboarding_test"

require "minitest/autorun"
require "rack/test"
require_relative "../app"

module TestHelper
  include Rack::Test::Methods

  def app
    Basic4::OnboardingApp
  end

  def setup
    Basic4::DB.users.drop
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

  # Auth is header-based now: in production the gateway validates the JWT and
  # forwards X-User-*; these helpers play the gateway's part by setting those
  # headers (persisted across requests by rack-test) from a user hash. Call
  # after any step that changes role/step so the forwarded claims stay current.
  def auth_as(user)
    return user unless user
    header "X-User-Id",   user["id"]
    header "X-User-Role", user["role"]
    header "X-User-Step", user["step"]
    user
  end

  def auth_from_response
    auth_as(JSON.parse(last_response.body)["user"])
  end

  def signout!
    header "X-User-Id",   nil
    header "X-User-Role", nil
    header "X-User-Step", nil
  end

  # /api/login lives in the Identity service now (tested there). For monolith
  # tests, "switching user" just means presenting that user's identity — the
  # part the gateway would forward — so we look the user up and set the headers.
  def login!(email: "ada@example.com", password: "password1")
    doc = Basic4::DB.users.find(email: email).first
    auth_as("id" => doc["_id"], "role" => doc["role"], "step" => doc["step"])
  end

  def signup!(email: "ada@example.com", password: "password1", name: "Ada")
    post_json "/api/signup", email: email, password: password, name: name
    auth_from_response
  end

  SHIP = {
    line1: "1 Market St", city: "San Francisco", region: "CA",
    postal_code: "94105", country: "US"
  }.freeze

  # Completes buyer onboarding: signup -> verify -> shipping. Returns a buyer
  # at step "done", role "buyer".
  def complete_onboarding!(email: "ada@example.com", password: "password1", name: "Ada")
    user = signup!(email: email, password: password, name: name)
    post_json "/api/onboarding/verify-email", token: stored_token(user["id"])
    auth_from_response
    post_json "/api/onboarding/shipping-address", SHIP
    auth_from_response
  end

  # Buyer onboarding + the "become a seller" upgrade. Returns a seller.
  def complete_seller_onboarding!(email: "ada@example.com", password: "password1", name: "Ada")
    complete_onboarding!(email: email, password: password, name: name)
    post_json "/api/onboarding/become-seller"
    auth_from_response
    post_json "/api/onboarding/credit-score",
              income: 80_000, employment: "employed", debt: 10_000, history_years: 5
    auth_from_response
  end

  # Seeds a back-office admin straight through the container (admins are never
  # created via signup), the same way bin/create_admin does.
  def create_admin!(email: "admin@example.com", password: "password1", name: "Admin")
    c = Basic4::Container.production
    user = Basic4::User.create_admin(
      id:            c[:tokens].user_id,
      email:         email,
      name:          name,
      password_hash: c[:password_hasher].hash(password),
      at:            c[:clock].now
    )
    c[:user_repository].store(user)
    user
  end

  # Seeds an admin and signs in as them. Returns the presented user.
  def sign_in_admin!(email: "admin@example.com", password: "password1")
    create_admin!(email: email, password: password)
    login!(email: email, password: password)
  end

  def stored_token(user_id)
    Basic4::DB.users.find(_id: user_id).first["email_verification"]["token"]
  end

  def stored_reset_token(user_id)
    pr = Basic4::DB.users.find(_id: user_id).first["password_reset"]
    pr && pr["token"]
  end
end
