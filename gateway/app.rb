require "sinatra/base"
require "net/http"
require "uri"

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

      # Transparently forwards the current request to the backend and copies the
      # response back — method, path+query, headers (incl. Cookie/Authorization),
      # and the raw body (so multipart image uploads pass through untouched).
      def proxy!
        uri = URI.join(backend_url, request.fullpath)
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
          # Preserve the client's Host (e.g. localhost:8080) rather than letting
          # net/http substitute the backend address — the backend's host
          # authorization permits localhost but not the internal service name.
          upstream[name] = value
        end
        upstream["X-Forwarded-Host"] = request.host_with_port
        upstream["X-Forwarded-For"]  = request.ip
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
