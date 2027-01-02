require "rack"
require "rack_app"
require "webrick"

# @async
# @param writer [Ruby::Rack::StreamWriter]
# @param done [Ruby::Rack::StreamDone]
# @return [void]
def stream_ticks(writer, done)
  writer.call("data: one\n\n")
  defer RubyRuntime.sleep_async(0.01)
  writer.call("data: two\n\n")
  done.call
end

if ARGV.length == 0
  puts "usage: ./file PORT [WORKERS=4]"
  Process.exit 0
end

port = ARGV.length > 0 ? ARGV[0].to_i : 9292
workers = ARGV.length > 1 ? ARGV[1].to_i : 4


app = Ruby::RackApp::App.new
app.before do |ctx|
  ctx.set_header("X-Server", "Ruby2Vala-WEBrick")
end

app.get("/ping") do |ctx|
  "pong"
end

app.namespace("/api/v1") do
  app.get("/users/:id") do |ctx|
    ctx.json("{\"id\":\"#{ctx.params["id"]}\",\"role\":\"#{ctx.params["role"]}\"}")
  end
end

app.get("/sync-stream") do |ctx|
  ctx.stream("text/plain", 200) do |writer,done|
    writer.call("foo\n")
    writer.call("bar\n")
    done.call
  end
end

app.get("/sync-events") do |ctx|
  ctx.stream("text/event-stream", 200) do |writer,done|
    writer.call("data: one\n\n")
    writer.call("data: two\n\n")
    done.call
  end
end

app.get("/async-sleep") do |ctx|
  ctx.stream("text/event-stream", 200) do |writer, done|
    writer.call("data: one\n\n")
    await sleep_async(1)
    writer.call("data: two\n\n")
    done.call
  end
end

app.get("/gen-stream") do |ctx|
  ctx.stream("text/plain; charset=utf-8", 200) do |writer, done|
    gen = Generator.new do
      (1..5).each do |n|
        defer(n)
      end
    end
    evens = gen.select { |x| (x % 2) == 0 }
    for v in evens
      writer.call("item:#{v}\n")
    end
    done.call
  end
end

app.get("/async-events") do |ctx|
  ctx.stream("text/event-stream", 200) do |writer, done|
    method(:stream_ticks).begin(writer, done)
  end
end

server = Ruby::WEBrick::HTTPServer.new(port, "127.0.0.1")
server.mount_rack("/", app)

server.mount_rack("/proc", nil) do 
  [200,"",["body"]]
end
require 'time'
server.mount_rack "/proc2", ->(env) {
  case env["PATH_INFO"]
  when "/proc2"
    [200, { "content-type" => "text/html" }, ["<h1>Welcome Home</h1>"]]
  when "/proc2/time"
    [200, { "content-type" => "text/plain" }, [Time.now.to_s]]
  else
    [404, { "content-type" => "text/plain" }, ["Not Found"]]
  end
}
require 'uri'
server.mount_rack("/json", nil) {|env|
  req = Rack::Request.from_env(env)
  params = URI.parse_params(req.query_string) do |a|
    if a[0] == "name"
      a[1] = "***" if a[1]=="larry"
    end
    
    next a
  end
  name = params["name"] || "Guest"
  payload = { greeting: "Hello, #{name}!", method: req.request_method }.to_json

  [200, { "content-type" => "application/json" }, [payload]]
}

puts "Listening on http://127.0.0.1:#{port} with #{workers} SO_REUSEPORT workers (Ctrl+C to stop)"
puts "Benchmark with:"
puts "  wrk -t4 -c64 -d5s http://127.0.0.1:#{port}/ping"
puts "  wrk -t4 -c64 -d5s 'http://127.0.0.1:#{port}/api/v1/users/42?role=admin'"

server.start_workers(workers)
server.join_workers
