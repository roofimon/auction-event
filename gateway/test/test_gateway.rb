ENV["RACK_ENV"] = "test"
# Point the proxy at a guaranteed-closed port so the proxy path is deterministic
# regardless of whether a real backend happens to be running locally.
ENV["BACKEND_URL"] = "http://127.0.0.1:1"

require "minitest/autorun"
require "rack/test"
require_relative "../app"

# Gateway unit tests. These cover the static front-end the gateway owns and its
# own health endpoint. The reverse-proxy path is exercised by the end-to-end
# smoke test against a running backend (it needs a live upstream), not here.
class TestGateway < Minitest::Test
  include Rack::Test::Methods

  def app
    Basic4::Gateway
  end

  def test_health
    get "/healthz"
    assert_equal 200, last_response.status
    assert_includes last_response.body, "gateway"
  end

  def test_home_serves_storefront
    get "/"
    assert_equal 200, last_response.status
    assert_includes last_response.body, "/js/browse.js"
  end

  def test_browse_page_is_served
    get "/browse"
    assert_equal 200, last_response.status
    assert_includes last_response.body, "/js/browse.js"
  end

  def test_onboarding_app_served_at_app
    get "/app"
    assert_equal 200, last_response.status
    assert_includes last_response.body, "/js/app.js"
  end

  def test_admin_page_is_served
    get "/admin"
    assert_equal 200, last_response.status
    assert_includes last_response.body, "/js/admin.js"
  end

  def test_unknown_api_without_backend_returns_502
    # No backend configured in test → the proxy surfaces a clean 502, not a crash.
    get "/api/health"
    assert_equal 502, last_response.status
    assert_includes last_response.body, "backend unreachable"
  end

  # ── JWT → identity translation ──────────────────────────────────
  def test_decode_jwt_roundtrip
    token = Basic4::JWT.encode({ sub: "u1", role: "admin", step: "done" }, Basic4::Gateway.jwt_secret)
    claims = Basic4::Gateway.decode_jwt(token)
    assert_equal "u1", claims["sub"]
    assert_equal "admin", claims["role"]
  end

  def test_decode_jwt_rejects_tampered
    token = Basic4::JWT.encode({ sub: "u1" }, Basic4::Gateway.jwt_secret)
    assert_nil Basic4::Gateway.decode_jwt("#{token}x")
  end
end
