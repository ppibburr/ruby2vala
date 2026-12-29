require "rack"
require "webrick"

class HelloRackApp
  include Ruby::Rack::Application

  # @param env [Hash<String, String>]
  # @return [Dynamic]
  def call(env)
    req = Ruby::Rack::Request.from_env(env)
    return Ruby::Rack::Response.with_headers("rack:#{req.request_method}:#{req.path_info}", 200, { "Content-Type" => "text/plain" })
  end
end

class TestWebrickRack < RubyFullObject
  # @type [String]
  attr_accessor :ping_body
  # @type [String]
  attr_accessor :rack_body
  # @type [String]
  attr_accessor :rack_header
  # @type [String]
  attr_accessor :inline_body
  # @type [String]
  attr_accessor :tuple_body
  # @type [Integer]
  attr_accessor :tuple_status

  def initialize
    @ping_body = ""
    @rack_body = ""
    @rack_header = ""
    @inline_body = ""
    @tuple_body = ""
    @tuple_status = 0
  end

  # @param b [GLib.Bytes?]
  # @return [String]
  def bytes_to_str(b)
    res = ""
    <<~VALA
      if (b != null && b.get_data () != null) { res = (string) b.get_data (); }
    VALA
    return res
  end

  # @async
  # @param srv [Ruby::WEBrick::HTTPServer]
  # @param port [Integer]
  # @return [void]
  def run_http_checks(srv, port)
    defer RubyRuntime.sleep_async(0.01)

    session = Soup::Session.new

    m1 = Soup::Message.new("GET", "http://127.0.0.1:#{port}/ping?ok=1")
    b1 = defer session.send_and_read_async(m1, GLib::Priority::DEFAULT, nil)
    @ping_body = bytes_to_str(b1)

    m2 = Soup::Message.new("GET", "http://127.0.0.1:#{port}/app/items")
    b2 = defer session.send_and_read_async(m2, GLib::Priority::DEFAULT, nil)
    @rack_body = bytes_to_str(b2)
    @rack_header = m2.response_headers.get_one("X-Powered-By") || ""

    m3 = Soup::Message.new("GET", "http://127.0.0.1:#{port}/inline/proc")
    b3 = defer session.send_and_read_async(m3, GLib::Priority::DEFAULT, nil)
    @inline_body = bytes_to_str(b3)

    m4 = Soup::Message.new("GET", "http://127.0.0.1:#{port}/tuple")
    b4 = defer session.send_and_read_async(m4, GLib::Priority::DEFAULT, nil)
    @tuple_body = bytes_to_str(b4)
    @tuple_status = m4.status_code

    srv.shutdown
  end
end



base_app = HelloRackApp.new
wrapped_app = Ruby::Rack::HeaderMiddleware.new(base_app, "X-Powered-By", "Ruby2Vala")

server = Ruby::WEBrick::HTTPServer.new(0, "127.0.0.1")
server.mount_proc("/ping") do |req, res|
  # @type [Ruby::WEBrick::HTTPRequest]
  r = req
  res.status = 200
  res["Content-Type"] = "text/plain"
  res.body = "pong:#{r.query_string}"
end

server.mount_rack("/app", wrapped_app)
server.mount_rack("/inline") do |env|
  p = env["PATH_INFO"]
  Ruby::Rack::Response.new("inline:#{p}")
end


server.mount_rack("/tuple") do |env|
  [201, { "Content-Type" => "text/plain" }, ["tuple:created"]]
end

server.start
port = server.port
raise "Expected ephemeral WEBrick port > 0" if port <= 0

runner = TestWebrickRack.new
runner.method(:run_http_checks).begin(server, port)
server.join

raise "Expected 'pong:ok=1', got '#{runner.ping_body}'" if runner.ping_body != "pong:ok=1"
raise "Expected 'rack:GET:/app/items', got '#{runner.rack_body}'" if runner.rack_body != "rack:GET:/app/items"
raise "Expected X-Powered-By == 'Ruby2Vala', got '#{runner.rack_header}'" if runner.rack_header != "Ruby2Vala"
raise "Expected 'inline:/inline/proc', got '#{runner.inline_body}'" if runner.inline_body != "inline:/inline/proc"
raise "Expected tuple status 201, got #{runner.tuple_status}" if runner.tuple_status != 201
raise "Expected 'tuple:created', got '#{runner.tuple_body}'" if runner.tuple_body != "tuple:created"

puts "test_webrick_rack OK"
