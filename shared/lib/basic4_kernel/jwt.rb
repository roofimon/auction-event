# Basic4::JWT — a tiny, dependency-free HS256 JWT (stdlib OpenSSL/Base64/JSON
# only). Deliberately minimal: enough to issue identity tokens from the auth
# authority and verify them at the gateway. Not a general JWT library.
require "openssl"
require "base64"
require "json"

module Basic4
  module JWT
    ALG    = "HS256"
    HEADER = { "alg" => ALG, "typ" => "JWT" }.freeze

    module_function

    # Signs `payload` (a Hash) and returns the compact token string. Adds
    # standard `iat`/`exp` claims; `ttl` is in seconds.
    def encode(payload, secret, ttl: 24 * 60 * 60, now: Time.now.to_i)
      claims = payload.transform_keys(&:to_s).merge("iat" => now, "exp" => now + ttl)
      signing_input = "#{b64(JSON.generate(HEADER))}.#{b64(JSON.generate(claims))}"
      "#{signing_input}.#{b64(sign(signing_input, secret))}"
    end

    # Returns the claims Hash, or nil if the token is missing, malformed,
    # tampered with, or expired. Never raises.
    def decode(token, secret, now: Time.now.to_i)
      return nil unless token.is_a?(String)
      header_b64, payload_b64, sig_b64 = token.split(".")
      return nil unless header_b64 && payload_b64 && sig_b64

      expected = b64(sign("#{header_b64}.#{payload_b64}", secret))
      return nil unless secure_compare(expected, sig_b64)

      claims = JSON.parse(ub64(payload_b64))
      return nil if claims["exp"] && now >= claims["exp"].to_i
      claims
    rescue JSON::ParserError, ArgumentError
      nil
    end

    def b64(bytes)
      Base64.urlsafe_encode64(bytes, padding: false)
    end

    def ub64(str)
      padded = str.tr("-_", "+/")
      padded += "=" * ((4 - padded.length % 4) % 4)
      Base64.strict_decode64(padded)
    end

    def sign(input, secret)
      OpenSSL::HMAC.digest("SHA256", secret.to_s, input)
    end

    def secure_compare(a, b)
      a.bytesize == b.bytesize && OpenSSL.fixed_length_secure_compare(a, b)
    rescue StandardError
      a == b
    end
  end
end
