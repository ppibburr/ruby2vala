require 'socket' # had to add
require "aserver"

class EchoServer < AServer
  def initialize(port, host = "127.0.0.1"); super(port, host); end

  # @async
  # @param io [Ruby::TCPSocket]
  # @return [void]
  def serve(io)
    line = defer io.gets_async
    msg = line != nil ? line.strip : ""
    io.puts("ECHO:#{msg}")
    io.flush
  end
end

server = EchoServer.new(0, "127.0.0.1")
raise "Expected server.stopped? == true before start" if !server.stopped?

server.start
port = server.port
raise "Expected ephemeral port > 0" if port <= 0
raise "Expected server.stopped? == false after start" if server.stopped?

@replies = []

# @async
# @param srv [EchoServer]
# @param port [Integer]
def run_concurrent_clients(srv, port)
  defer RubyRuntime.sleep_async(0.01)

  c1 = Ruby::TCPSocket.new("127.0.0.1", port)
  c2 = Ruby::TCPSocket.new("127.0.0.1", port)

  c1.puts("first")
  c1.flush
  c2.puts("second")
  c2.flush

  r1 = defer c1.gets_async
  r2 = defer c2.gets_async

  @replies << (r1 != nil ? r1.strip : "")
  @replies << (r2 != nil ? r2.strip : "")

  c1.close
  c2.close
  srv.stop
end

method(:run_concurrent_clients).begin(server, port)
server.join

raise "Expected server.stopped? == true after stop" if !server.stopped?
raise "Expected 2 replies, got #{@replies.length}" if @replies.length != 2
raise "Expected ECHO:first, got #{@replies[0]}" if @replies[0] != "ECHO:first"
raise "Expected ECHO:second, got #{@replies[1]}" if @replies[1] != "ECHO:second"

puts "test_aserver OK"
