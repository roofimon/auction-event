require "sinatra/base"
require "net/http"
require "uri"
require_relative "lib/jwt"

module Basic4
  # API gateway / BFF. Serves the SPA + storefront + admin static front-end and
  # reverse-proxies every /api/* request to a backend. During the strangler
  # migration BACKEND_URL points at the monolith; later it points at the
  # individual services (routed per path prefix).
  class Gateway < Sinatra::Base
    set :root, File.expand_path("..", __FILE__)
    set :public_folder, File.expand_path("../public", __FILE__)
    set :views, File.expand_path("../views", __FILE__)

    configure :development do
      set :static_cache_control, [:no_cache]
    end

    # Hop-by-hop headers must not be forwarded across a proxy (RFC 7230 §6.1).
    HOP_BY_HOP = %w[
      connection keep-alive proxy-authenticate proxy-authorization
      te trailer transfer-encoding upgrade
    ].freeze

    # Identity headers the gateway derives from the JWT. Any client-supplied
    # copies are dropped so a caller can't spoof identity to the backend.
    IDENTITY_HEADERS = %w[X-User-Id X-User-Role X-User-Step X-User-Name].freeze

    # Decodes a bearer token from this request, or nil. Exposed for tests.
    def self.decode_jwt(token, secret = jwt_secret)
      Basic4::JWT.decode(token, secret)
    end

    def self.jwt_secret
      ENV.fetch("JWT_SECRET", "dev-insecure-secret-change-me")
    end

    # ── static front-end (served by the gateway itself) ───────────
    get("/")       { erb :browse }
    get("/app")    { erb :index }
    get("/browse") { erb :browse }
    get("/admin")  { erb :admin }

    get "/healthz" do
      content_type :json
      '{"status":"ok","role":"gateway"}'
    end

    # ── reverse proxy: everything under /api/* → BACKEND_URL ───────
    %i[get post put patch delete].each do |verb|
      send(verb, "/api/*") { proxy! }
    end

    helpers do
      def backend_url
        ENV.fetch("BACKEND_URL", "http://localhost:4567")
      end

      def identity_url
        ENV.fetch("IDENTITY_URL", backend_url)
      end

      def bidding_url
        ENV.fetch("BIDDING_URL", backend_url)
      end

      # Path → upstream routing. Auth/account endpoints go to Identity; placing a
      # bid goes to the bidding service; everything else (products, admin) to
      # product-auction (BACKEND_URL). Each falls back to BACKEND_URL when its
      # env var is unset, so the gateway still works before a service is split.
      IDENTITY_ROUTES = [
        "/api/login", "/api/me", "/api/profile", "/api/password/",
        "/api/signup", "/api/check-existing", "/api/onboarding/", "/api/signout"
      ].freeze
      BID_ROUTE = %r{\A/api/products/[^/]+/bid\z}.freeze

      def upstream_for(path)
        return bidding_url  if path.match?(BID_ROUTE)
        return identity_url if IDENTITY_ROUTES.any? { |r| path == r || path.start_with?(r) }
        backend_url
      end

      # Transparently forwards the current request to the backend and copies the
      # response back — method, path+query, headers (incl. Cookie/Authorization),
      # and the raw body (so multipart image uploads pass through untouched).
      def proxy!
        uri = URI.join(upstream_for(request.path), request.fullpath)
        klass = Net::HTTP.const_get(request.request_method.capitalize)
        upstream = klass.new(uri)

        forward_request_headers(upstream)
        body = request.body ? request.body.read : ""
        unless body.empty?
          upstream.body = body
          upstream.content_type = request.media_type if request.media_type
        end

        response = Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == "https") do |http|
          http.request(upstream)
        end

        copy_response(response)
      rescue SystemCallError, SocketError, Net::OpenTimeout, Net::ReadTimeout => e
        status 502
        content_type :json
        %({"error":"gateway: backend unreachable","detail":#{e.message.inspect}})
      end

      def forward_request_headers(upstream)
        request.env.each do |key, value|
          next unless key.start_with?("HTTP_")
          name = key.sub(/\AHTTP_/, "").split("_").map(&:capitalize).join("-")
          next if HOP_BY_HOP.include?(name.downcase)
          # Never forward a client-supplied identity header — those are the
          # gateway's to set, from the verified token (below).
          next if IDENTITY_HEADERS.any? { |h| h.casecmp?(name) }
          # Preserve the client's Host (e.g. localhost:8080) rather than letting
          # net/http substitute the backend address — the backend's host
          # authorization permits localhost but not the internal service name.
          upstream[name] = value
        end
        upstream["X-Forwarded-Host"] = request.host_with_port
        upstream["X-Forwarded-For"]  = request.ip
        forward_identity(upstream)
      end

      # Translate a valid bearer token into trusted identity headers. An absent,
      # malformed, or expired token simply yields no identity — the backend then
      # enforces its own auth (401/403). The gateway never rejects here, so
      # public routes keep working even with a stale token.
      def forward_identity(upstream)
        header = request.env["HTTP_AUTHORIZATION"].to_s
        token  = header[/\ABearer\s+(.+)\z/i, 1]
        claims = token && Basic4::Gateway.decode_jwt(token)
        return unless claims
        upstream["X-User-Id"]   = claims["sub"].to_s
        upstream["X-User-Role"] = claims["role"].to_s
        upstream["X-User-Step"] = claims["step"].to_s
        upstream["X-User-Name"] = claims["name"].to_s
      end

      def copy_response(response)
        status response.code.to_i
        response.each_header do |name, value|
          next if HOP_BY_HOP.include?(name.downcase)
          next if name.casecmp?("Content-Length") || name.casecmp?("Set-Cookie")
          headers[name] = value
        end
        # Net::HTTP collapses duplicate Set-Cookie into one field; get_fields
        # preserves each. Rack 3 accepts an array of cookie strings.
        cookies = response.get_fields("Set-Cookie")
        headers["Set-Cookie"] = cookies if cookies && !cookies.empty?
        response.body
      end
    end
  end
end
