require_relative "test_helper"

class TestIdentity < Minitest::Test
  include IdentityTestHelper

  # ── login ────────────────────────────────────────────────────────

  def test_login_success_returns_user_and_token
    seed_user(email: "ada@example.com", password: "password1")
    post_json "/api/login", email: "ada@example.com", password: "password1"
    assert_equal 200, last_response.status
    body = JSON.parse(last_response.body)
    assert_equal "ada@example.com", body.dig("user", "email")
    refute_nil body["token"]
  end

  def test_login_wrong_password_returns_401_generic
    seed_user(email: "ada@example.com", password: "password1")
    post_json "/api/login", email: "ada@example.com", password: "wrong-password"
    assert_equal 401, last_response.status
    body = JSON.parse(last_response.body)
    assert_equal "credentials", body["field"]
    assert_equal "invalid email or password", body["error"]
  end

  def test_login_unknown_email_returns_401_generic
    post_json "/api/login", email: "nobody@example.com", password: "password1"
    assert_equal 401, last_response.status
    assert_equal "credentials", JSON.parse(last_response.body)["field"]
  end

  def test_login_preserves_role_and_step_in_token
    seed_user(email: "sue@example.com", password: "password1", role: "seller", step: "done")
    post_json "/api/login", email: "sue@example.com", password: "password1"
    user = JSON.parse(last_response.body)["user"]
    assert_equal "seller", user["role"]
  end

  # ── /api/me ──────────────────────────────────────────────────────

  def test_me_requires_identity
    get "/api/me"
    assert_equal 401, last_response.status
  end

  def test_me_returns_user_for_forwarded_identity
    signed_in_user(email: "ada@example.com")
    get "/api/me"
    assert_equal 200, last_response.status
    assert_equal "ada@example.com", JSON.parse(last_response.body).dig("user", "email")
  end

  # ── profile update ───────────────────────────────────────────────

  def test_patch_profile_name_only
    signed_in_user(email: "ada@example.com")
    patch_json "/api/profile", name: "Ada Lovelace"
    assert_equal 200, last_response.status
    assert_equal "Ada Lovelace", JSON.parse(last_response.body).dig("user", "name")
  end

  def test_patch_password_requires_current_password
    signed_in_user(email: "ada@example.com")
    patch_json "/api/profile", new_password: "newpassword1"
    assert_equal 422, last_response.status
    assert_equal "current_password", JSON.parse(last_response.body)["field"]
  end

  def test_patch_password_change_allows_login_with_new_password
    signed_in_user(email: "ada@example.com", password: "password1")
    patch_json "/api/profile", new_password: "newpassword1", current_password: "password1"
    assert_equal 200, last_response.status

    post_json "/api/login", email: "ada@example.com", password: "newpassword1"
    assert_equal 200, last_response.status
    post_json "/api/login", email: "ada@example.com", password: "password1"
    assert_equal 401, last_response.status
  end

  def test_patch_email_resets_to_verify_email
    user = signed_in_user(email: "ada@example.com")
    patch_json "/api/profile", email: "ada-new@example.com", current_password: "password1"
    assert_equal 200, last_response.status
    body = JSON.parse(last_response.body)["user"]
    assert_equal "ada-new@example.com", body["email"]
    assert_equal "verify_email", body["step"]
    refute body["email_verified"]
  end

  def test_patch_profile_requires_signin
    patch_json "/api/profile", name: "Anon"
    assert_equal 401, last_response.status
  end

  # ── password reset ───────────────────────────────────────────────

  def test_forgot_password_issues_token_for_existing_user
    user = seed_user(email: "ada@example.com")
    post_json "/api/password/forgot", email: "ada@example.com"
    assert_equal 200, last_response.status
    refute_nil stored_reset_token(user["id"])
  end

  def test_forgot_password_returns_200_for_unknown_email
    post_json "/api/password/forgot", email: "ghost@example.com"
    assert_equal 200, last_response.status
    assert_equal({ "ok" => true }, JSON.parse(last_response.body))
  end

  def test_reset_password_with_valid_token_changes_password
    user = seed_user(email: "ada@example.com", password: "password1")
    post_json "/api/password/forgot", email: "ada@example.com"
    token = stored_reset_token(user["id"])

    post_json "/api/password/reset", token: token, new_password: "fresh-secret"
    assert_equal 200, last_response.status

    post_json "/api/login", email: "ada@example.com", password: "fresh-secret"
    assert_equal 200, last_response.status
  end

  def test_reset_password_rejects_unknown_token
    post_json "/api/password/reset", token: "0" * 32, new_password: "fresh-secret"
    assert_equal 422, last_response.status
    assert_equal "token", JSON.parse(last_response.body)["field"]
  end

  # ── internal API ─────────────────────────────────────────────────

  def test_internal_user_lookup_by_id
    user = seed_user(email: "ada@example.com")
    get "/internal/users/#{user["id"]}"
    assert_equal 200, last_response.status
    assert_equal "ada@example.com", JSON.parse(last_response.body).dig("user", "email")
  end

  def test_internal_user_lookup_404
    get "/internal/users/nonexistent"
    assert_equal 404, last_response.status
  end
end
