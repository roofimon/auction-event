# events-logger — subscribes to every Basic4 domain event and prints it.
# A standalone async consumer that demonstrates the event bus: domain events
# published by the other services fan out here with no coupling back to them.
#
# Raw NATS protocol over a TCP socket (stdlib only — no gem):
#   SUB <subject> <sid>\r\n          subscribe
#   MSG <subject> <sid> <#bytes>\r\n<payload>\r\n   delivery
#   PING\r\n / PONG\r\n              keepalive
require "socket"

url  = ENV.fetch("NATS_URL", "nats://localhost:4222")
host, port = url.sub(%r{\Anats://}, "").split(":")
port = (port || 4222).to_i

$stdout.sync = true

loop do
  begin
    sock = TCPSocket.new(host, port)
    sock.gets # INFO greeting
    sock.write(%(CONNECT {"verbose":false,"pedantic":false,"name":"events-logger"}\r\n))
    sock.write("SUB basic4.> 1\r\n")
    puts "[events-logger] subscribed to basic4.> on #{host}:#{port}"

    while (line = sock.gets)
      if line.start_with?("PING")
        sock.write("PONG\r\n")
      elsif line.start_with?("MSG")
        # MSG <subject> <sid> <#bytes>
        _msg, subject, _sid, size = line.split(" ")
        payload = sock.read(size.to_i).to_s
        sock.read(2) # trailing \r\n
        puts "[event] #{subject} #{payload}"
      end
    end
    raise "connection closed"
  rescue StandardError => e
    warn "[events-logger] #{e.message}; reconnecting in 2s"
    sleep 2
  end
end
