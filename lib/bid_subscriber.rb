# Background consumer: folds BidPlaced events into the product read-model. This
# is the eventual-consistency half of the split — bidding records & validates a
# bid and emits BidPlaced; here product-auction updates its denormalized current
# bid asynchronously. Raw NATS over a socket (stdlib only); reconnects on drop.
require "socket"
require "json"
require_relative "basic4/product_auction/application/apply_bid"

module Basic4
  module BidSubscriber
    module_function

    # Spawns the subscriber in a background thread. No-op without NATS_URL.
    def start
      url = ENV["NATS_URL"]
      return unless url && !url.empty?
      Thread.new { run(url) }
    end

    def run(url)
      host, port = url.sub(%r{\Anats://}, "").split(":")
      port = (port || 4222).to_i
      loop do
        begin
          sock = TCPSocket.new(host, port)
          sock.gets # INFO
          sock.write(%(CONNECT {"verbose":false,"pedantic":false,"name":"product-auction"}\r\n))
          sock.write("SUB basic4.BidPlaced 1\r\n")
          warn "[product-auction] subscribed to basic4.BidPlaced"
          while (line = sock.gets)
            if line.start_with?("PING")
              sock.write("PONG\r\n")
            elsif line.start_with?("MSG")
              _msg, _subject, _sid, size = line.split(" ")
              payload = sock.read(size.to_i).to_s
              sock.read(2) # trailing CRLF
              handle(payload)
            end
          end
          raise "connection closed"
        rescue StandardError => e
          warn "[product-auction] bid subscriber: #{e.message}; reconnecting in 2s"
          sleep 2
        end
      end
    end

    def handle(payload)
      data = JSON.parse(payload)
      Basic4::ProductAuction::Application::ApplyBid.call(
        data["productId"], data["amountCents"], data["bidderId"], data["bidCount"]
      )
    rescue StandardError => e
      warn "[product-auction] apply bid failed: #{e.message}"
    end
  end
end
