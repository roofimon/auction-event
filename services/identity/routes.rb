module Basic4
  class IdentityApp < Sinatra::Base
    get "/api/health" do
      json status: "ok", role: "identity",
           db: (Basic4::DB.client.database.command(ping: 1).ok? ? "up" : "down")
    rescue => e
      status 503
      json status: "degraded", error: e.message
    end

    # ── auth ──────────────────────────────────────────────────────

    post "/api/login" do
      body = json_body
      result = Basic4::Identity::Application::AuthenticateUser.call(
        Basic4::Identity::Application::Inputs::Login.new(email: body["email"], password: body["password"])
      )
      respond_with(result, failure_status: 401) { |user| json_user(user) }
    end

    get "/api/me" do
      user = current_user
      halt 401, json(error: "not signed in") unless user
      json_user(user)
    end

    # ── account management ────────────────────────────────────────

    patch "/api/profile" do
      require_user!
      body = json_body
      result = Basic4::Identity::Application::UpdateProfile.call(
        user_id,
        Basic4::Identity::Application::Inputs::ProfileUpdate.new(
          name:             body["name"],
          email:            body["email"],
          current_password: body["current_password"],
          new_password:     body["new_password"]
        )
      )
      respond_with(result) { |user| json_user(user) }
    end

    post "/api/password/forgot" do
      body = json_body
      Basic4::Identity::Application::RequestPasswordReset.call(
        Basic4::Identity::Application::Inputs::PasswordResetRequest.new(email: body["email"])
      )
      json ok: true
    end

    post "/api/password/reset" do
      body = json_body
      result = Basic4::Identity::Application::ResetPassword.call(
        Basic4::Identity::Application::Inputs::PasswordResetSubmit.new(
          token: body["token"], new_password: body["new_password"]
        )
      )
      respond_with(result) { json ok: true }
    end

    # ── internal API ──────────────────────────────────────────────
    # Service-to-service reads for the workflow services (Phase 3). Not exposed
    # through the gateway. Identity is the system of record for users.

    get "/internal/users/:id" do
      user = Basic4::Container.production[:user_repository].find_by_id(params["id"])
      halt 404, json(error: "not found") unless user
      json user: Present.call(user)
    end
  end
end
