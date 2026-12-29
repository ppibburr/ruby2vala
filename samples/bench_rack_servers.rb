require "rack"
require "rack_app"
require "webrick"

class BenchRunner < RubyFullObject
  # @type [Integer]
  attr_accessor :iterations
  # @type [Float]
  attr_accessor :raw_ms
  # @type [Float]
  attr_accessor :app_static_ms
  # @type [Float]
  attr_accessor :app_param_ms

  # @param iterations [Integer]
  def initialize(iterations = 1000)
    @iterations = iterations
    @raw_ms = 0.0
    @app_static_ms = 0.0
    @app_param_ms = 0.0
  end

  # @param session [Soup::Session]
  # @param url [String]
  # @param count [Integer]
  # @return [Float]
  # @async
  def bench_url(session, url, count)
    # Warmup
    w = 0
    while w < 25
      wm = Soup::Message.new("GET", url)
      defer session.send_and_read_async(wm, GLib::Priority::DEFAULT, nil)
      w += 1
    end

    t0 = GLib.get_monotonic_time
    i = 0
    while i < count
      msg = Soup::Message.new("GET", url)
      defer session.send_and_read_async(msg, GLib::Priority::DEFAULT, nil)
      i += 1
    end
    t1 = GLib.get_monotonic_time
    return (t1 - t0) / 1000.0
  end

  # @async
  # @param raw_srv [Ruby::WEBrick::HTTPServer]
  # @param raw_port [Integer]
  # @param app_srv [Ruby::WEBrick::HTTPServer]
  # @param app_port [Integer]
  # @return [void]
  def run_all(raw_srv, raw_port, app_srv, app_port)
    defer RubyRuntime.sleep_async(0.02)
    session = Soup::Session.new

    raw_url = "http://127.0.0.1:#{raw_port}/raw"
    app_static_url = "http://127.0.0.1:#{app_port}/ping"
    app_param_url = "http://127.0.0.1:#{app_port}/api/v1/users/42?role=admin"

    @raw_ms = defer bench_url(session, raw_url, @iterations)
    @app_static_ms = defer bench_url(session, app_static_url, @iterations)
    @app_param_ms = defer bench_url(session, app_param_url, @iterations)

    raw_srv.shutdown
    app_srv.shutdown
  end
end

# 1. Server A: Raw Rack tuple handler `-> { [200, headers, [body]] }`
raw_server = Ruby::WEBrick::HTTPServer.new(0, "127.0.0.1")
raw_server.mount_rack("/raw") do |env|
  [200, { "Content-Type" => "text/plain" }, ["pong"]]
end
raw_server.start

# 2. Server B: Full Ruby::RackApp::App microframework
app = Ruby::RackApp::App.new
app.before do |ctx|
  ctx.set_header("X-Bench", "1")
end

app.get("/ping") do |ctx|
  "pong"
end

app.namespace("/api/v1") do
  app.get("/users/:id") do |ctx|
    ctx.json("{\"id\":\"#{ctx.params["id"]}\",\"role\":\"#{ctx.params["role"]}\"}")
  end
end

app_server = Ruby::WEBrick::HTTPServer.new(0, "127.0.0.1")
app_server.mount_rack("/", app)
app_server.start

iters = 1000
runner = BenchRunner.new(iters)
runner.method(:run_all).begin(raw_server, raw_server.port, app_server, app_server.port)
raw_server.join

raw_rps = (iters * 1000.0) / runner.raw_ms
app_static_rps = (iters * 1000.0) / runner.app_static_ms
app_param_rps = (iters * 1000.0) / runner.app_param_ms

puts "=== Ruby2Vala HTTP Benchmark (#{iters} sequential Soup requests/route) ==="
puts "1. Raw Rack tuple `[200, hdrs, [body]]` : #{runner.raw_ms} ms (#{raw_rps} req/s)"
puts "2. RackApp::App static `/ping`          : #{runner.app_static_ms} ms (#{app_static_rps} req/s)"
puts "3. RackApp::App `/api/v1/users/:id?q`   : #{runner.app_param_ms} ms (#{app_param_rps} req/s)"
