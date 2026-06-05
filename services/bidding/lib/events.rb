# Basic4::Events — a thin, fire-and-forget NATS publisher implemented over a
# raw TCP socket (stdlib only — no gem, so it works offline and keeps services
# dependency-light). Resilient: if NATS_URL is unset or the broker is
# unreachable, publish is a no-op, so tests and local runs need no broker.
#
# NATS text protocol used here:
#   server greets with   INFO {...}\r\n
#   we send              CONNECT {...}\r\n
#   publish              PUB <subject> <#bytes>\r\n<payload>\r\n
#   keepalive            server sends PING\r\n, we reply PONG\r\n
require "json"
require "socket"
require "time"

module Basic4
  module Events
    module_function

    def publish(name, payload = {})
      sock = socket
      return unless sock
      body = payload.transform_keys(&:to_s).merge("event" => name, "at" => Time.now.utc.iso8601)
      msg  = JSON.generate(body)
      sock.write("PUB basic4.#{name} #{msg.bytesize}\r\n#{msg}\r\n")
    rescue StandardError => e
      warn "[events] publish #{name} failed: #{e.message}"
      @socket = nil # force a reconnect next time
    end

    # Lazily connects on first use; retries while still nil so a broker that
    # comes up after boot eventually gets picked up.
    def socket
      @socket ||= connect
    end

    def connect
      url = ENV["NATS_URL"]
      return nil unless url && !url.empty?
      host, port = parse(url)
      sock = TCPSocket.new(host, port)
      sock.gets # consume the INFO greeting
      sock.write(%(CONNECT {"verbose":false,"pedantic":false,"name":"basic4"}\r\n))
      keepalive(sock)
      sock
    rescue StandardError => e
      warn "[events] NATS unavailable (#{e.message}); events disabled"
      nil
    end

    # Background reader: answers server PINGs so the connection stays open.
    def keepalive(sock)
      Thread.new do
        while (line = sock.gets)
          sock.write("PONG\r\n") if line.start_with?("PING")
        end
      rescue StandardError
        # connection dropped; publish will reconnect
      end
    end

    def parse(url)
      hostport = url.sub(%r{\Anats://}, "")
      host, port = hostport.split(":")
      [host, (port || 4222).to_i]
    end
  end
end
