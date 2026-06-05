require "minitest/autorun"
require_relative "../shared/lib/basic4_kernel/jwt"

class TestJWT < Minitest::Test
  SECRET = "test-secret"

  def test_roundtrip_preserves_claims
    token = Basic4::JWT.encode({ sub: "u1", role: "seller", step: "done" }, SECRET)
    claims = Basic4::JWT.decode(token, SECRET)
    assert_equal "u1", claims["sub"]
    assert_equal "seller", claims["role"]
    assert_equal "done", claims["step"]
    assert claims["iat"] && claims["exp"]
  end

  def test_wrong_secret_rejected
    token = Basic4::JWT.encode({ sub: "u1" }, SECRET)
    assert_nil Basic4::JWT.decode(token, "other-secret")
  end

  def test_tampered_token_rejected
    token = Basic4::JWT.encode({ sub: "u1", role: "buyer" }, SECRET)
    assert_nil Basic4::JWT.decode("#{token}x", SECRET)
  end

  def test_expired_token_rejected
    token = Basic4::JWT.encode({ sub: "u1" }, SECRET, ttl: -1)
    assert_nil Basic4::JWT.decode(token, SECRET)
  end

  def test_garbage_rejected
    assert_nil Basic4::JWT.decode("not-a-jwt", SECRET)
    assert_nil Basic4::JWT.decode(nil, SECRET)
  end
end
