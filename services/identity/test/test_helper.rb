ENV["RACK_ENV"] = "test"
ENV["MONGO_DB"] = "basic4_identity_test"

require "minitest/autorun"
require "rack/test"
require_relative "../app"

module TestHelper
  include Rack::Test::Methods

  def app
    Basic4::IdentityApp
  end

  def setup
    Basic4::DB.users.drop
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

  # Plays the gateway's part: identity comes from forwarded headers.
  def auth_as(user)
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

  def login!(email: "ada@example.com", password: "password1")
    post_json "/api/login", email: email, password: password
    auth_from_response
  end

  # ── lifecycle helpers (Identity serves signup + onboarding) ──────

  SHIP = {
    line1: "1 Market St", city: "San Francisco", region: "CA",
    postal_code: "94105", country: "US"
  }.freeze

  def signup!(email: "ada@example.com", password: "password1", name: "Ada")
    post_json "/api/signup", email: email, password: password, name: name
    auth_from_response
  end

  # signup -> verify -> shipping. Returns a done buyer.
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

  # Seeds a user straight through the repo (Identity owns the store). Builds the
  # aggregate directly so a test can pick any role/step without walking the
  # whole onboarding flow. Returns the presented (Hash) user.
  def seed_user(email: "ada@example.com", password: "password1", name: "Ada",
                role: "buyer", step: "done", verified: true)
    c  = Basic4::Container.production
    at = c[:clock].now
    user = Basic4::User.new(
      id:                 c[:tokens].user_id,
      email:              email,
      name:               name,
      password_hash:      c[:password_hasher].hash(password),
      role:               role,
      step:               step,
      email_verification: Basic4::EmailVerification.new(
        token: nil, expires_at: nil, verified_at: verified ? at : nil
      ),
      credit_score:     nil,
      shipping_address: nil,
      password_reset:   nil,
      created_at:       at,
      updated_at:       at
    )
    c[:user_repository].store(user)
    # Return the same string-keyed shape the API emits (presenter uses symbols).
    JSON.parse(Basic4::UserPresenter.call(user).to_json)
  end

  # Seeds a user and authenticates as them (headers set). Returns the user.
  def signed_in_user(**opts)
    auth_as(seed_user(**opts))
  end

  def stored_token(user_id)
    Basic4::DB.users.find(_id: user_id).first["email_verification"]["token"]
  end

  def stored_reset_token(user_id)
    pr = Basic4::DB.users.find(_id: user_id).first["password_reset"]
    pr && pr["token"]
  end
end
