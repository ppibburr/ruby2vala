require "socket"

# 1. UNIXSocket.pair full-duplex IPC test
socks = UNIXSocket.pair
raise "Expected 2 sockets from UNIXSocket.pair" if socks.length != 2

s0 = socks[0]
s1 = socks[1]

s0.puts("ping over unix socket")
s0.flush
msg1 = s1.gets
raise "Expected 'ping over unix socket\\n', got #{msg1}" if msg1 != "ping over unix socket\n"

s1.puts("pong back")
s1.flush
msg2 = s0.gets
raise "Expected 'pong back\\n', got #{msg2}" if msg2 != "pong back\n"

s0.close
s1.close
raise "Expected s0.closed? == true" if !s0.closed?

# 2. Evented async TCPServer + TCPSocket roundtrip on GLib::MainLoop
server = TCPServer.new(0, "127.0.0.1")
port = server.local_port
raise "Expected ephemeral port > 0" if port <= 0

@tcp_reply = ""

# @async
# @param srv [TCPServer]
def handle_one_tcp(srv)
  client = defer srv.accept_async
  req = defer client.gets_async
  client.puts("echo: #{req != nil ? req.strip : ''}")
  client.flush
  client.close
  srv.close
end

# @async
# @param port [Integer]
# @param loop [GLib::MainLoop]
def run_tcp_client(port, loop)
  defer RubyRuntime.sleep_async(0.01)
  sock = TCPSocket.new("127.0.0.1", port)
  sock.puts("hello tcp")
  sock.flush
  line = defer sock.gets_async
  @tcp_reply = line != nil ? line.strip : ""
  sock.close
  loop.quit
end

loop = GLib::MainLoop.new
method(:handle_one_tcp).begin(server)
method(:run_tcp_client).begin(port, loop)
loop.run


raise "Expected 'echo: hello tcp', got '#{@tcp_reply}'" if @tcp_reply != "echo: hello tcp"

puts "test_socket OK"
