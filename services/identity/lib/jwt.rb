# Vendored copy of shared/lib/basic4_kernel/jwt.rb — each service's Docker build
# context is its own dir (excludes shared/), so the kernel JWT is vendored in.
# Keep in sync with the kernel original (same HS256/JSON wire format).
require "openssl"
require "base64"
require "json"

module Basic4
  module JWT
    ALG    = "HS256"
    HEADER = { "alg" => ALG, "typ" => "JWT" }.freeze

    module_function

    def encode(payload, secret, ttl: 24 * 60 * 60, now: Time.now.to_i)
      claims = payload.transform_keys(&:to_s).merge("iat" => now, "exp" => now + ttl)
      signing_input = "#{b64(JSON.generate(HEADER))}.#{b64(JSON.generate(claims))}"
      "#{signing_input}.#{b64(sign(signing_input, secret))}"
    end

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
