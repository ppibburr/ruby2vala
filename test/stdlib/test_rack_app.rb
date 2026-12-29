require "rack"
require "rack_app"
require "webrick"
require "file"

class TestRackApp < RubyFullObject
  # @type [String]
  attr_accessor :root_body
  # @type [String]
  attr_accessor :root_hdr
  # @type [String]
  attr_accessor :user_body
  # @type [String]
  attr_accessor :file_body
  # @type [String]
  attr_accessor :api_body
  # @type [Integer]
  attr_accessor :api_status
  # @type [String]
  attr_accessor :admin_body
  # @type [String]
  attr_accessor :not_found_body
  # @type [Integer]
  attr_accessor :not_found_status
  # @type [String]
  attr_accessor :lazy_hdr_body
  # @type [String]
  attr_accessor :download_body
  # @type [Integer]
  attr_accessor :download_len
  # @type [String]
  attr_accessor :stream_body
  # @type [String]
  attr_accessor :ws_reply
  # @type [String]
  attr_accessor :direct_ws_reply

  # @type [String]
  attr_accessor :gen_stream_body

  def initialize
    @root_body = ""
    @root_hdr = ""
    @user_body = ""
    @file_body = ""
    @api_body = ""
    @api_status = 0
    @admin_body = ""
    @not_found_body = ""
    @not_found_status = 0
    @lazy_hdr_body = ""
    @download_body = ""
    @download_len = 0
    @stream_body = ""
    @gen_stream_body = ""
  end

  # @param b [GLib.Bytes?]
  # @return [String]
  def bytes_to_str(b)
    res = ""
    <<~VALA
      if (b != null && b.get_data () != null) {
        res = ((string) b.get_data ()).ndup(b.get_size());
      }
    VALA
    return res
  end


  # @async
  # @param srv [Ruby::WEBrick::HTTPServer]
  # @param port [Integer]
  # @return [void]
  def run_checks(srv, port)
    defer RubyRuntime.sleep_async(0.01)
    session = Soup::Session.new
    base = "http://127.0.0.1:#{port}"

    m1 = Soup::Message.new("GET", "#{base}/")
    b1 = defer session.send_and_read_async(m1, GLib::Priority::DEFAULT, nil)
    @root_body = bytes_to_str(b1)
    @root_hdr = m1.response_headers.get_one("X-App") || ""

    m2 = Soup::Message.new("GET", "#{base}/users/42?role=admin")
    b2 = defer session.send_and_read_async(m2, GLib::Priority::DEFAULT, nil)
    @user_body = bytes_to_str(b2)

    m3 = Soup::Message.new("GET", "#{base}/files/docs/2026/spec.md")
    b3 = defer session.send_and_read_async(m3, GLib::Priority::DEFAULT, nil)
    @file_body = bytes_to_str(b3)

    m4 = Soup::Message.new("POST", "#{base}/api/v1/items")
    body_bytes = GLib::Bytes.new("widget".data)
    m4.set_request_body_from_bytes("text/plain", body_bytes)
    b4 = defer session.send_and_read_async(m4, GLib::Priority::DEFAULT, nil)
    @api_body = bytes_to_str(b4)
    @api_status = m4.status_code

    m5 = Soup::Message.new("GET", "#{base}/admin/stats")
    b5 = defer session.send_and_read_async(m5, GLib::Priority::DEFAULT, nil)
    @admin_body = bytes_to_str(b5)

    m6 = Soup::Message.new("GET", "#{base}/missing/route")
    b6 = defer session.send_and_read_async(m6, GLib::Priority::DEFAULT, nil)
    @not_found_body = bytes_to_str(b6)
    @not_found_status = m6.status_code

    # 7. Zero-copy lazy header lookup (`ctx.request.header`)
    m7 = Soup::Message.new("GET", "#{base}/header-check")
    m7.request_headers.append("X-Custom-Token", "secret-xyz")
    b7 = defer session.send_and_read_async(m7, GLib::Priority::DEFAULT, nil)
    @lazy_hdr_body = bytes_to_str(b7)

    # 8. Tier 2: Fixed-length multi-chunk `ctx.send_file` (> 64 KB)
    m8 = Soup::Message.new("GET", "#{base}/download")
    b8 = defer session.send_and_read_async(m8, GLib::Priority::DEFAULT, nil)
    @download_body = bytes_to_str(b8)
    @download_len = m8.response_headers.get_content_length

    # 9. Tier 3: Chunked progressive `ctx.stream`
    m9 = Soup::Message.new("GET", "#{base}/events")
    b9 = defer session.send_and_read_async(m9, GLib::Priority::DEFAULT, nil)
    @stream_body = bytes_to_str(b9)
    
    # 10. Tier 3 + Generator + Enumerable streaming
    m10 = Soup::Message.new("GET", "#{base}/gen-stream")
    b10 = defer session.send_and_read_async(m10, GLib::Priority::DEFAULT, nil)
    @gen_stream_body = bytes_to_str(b10)


    # 11. WebSocket roundtrip (`app.ws("/ws")` & `server.mount_ws("/direct-ws")`)
    ws_msg1 = Soup::Message.new("GET", "ws://127.0.0.1:#{port}/ws")
    ws_conn1 = defer session.websocket_connect_async(ws_msg1, nil, nil, GLib::Priority::DEFAULT, nil)
    ws_conn1.method(:message).connect do |wtype, wdata|
      if wtype == Soup::WebsocketDataType::TEXT
        @ws_reply = wdata.to_s
      end
    end
    ws_conn1.send_text("ping")
    defer RubyRuntime.sleep_async(0.02)
    ws_conn1.close(Soup::WebsocketCloseCode::NORMAL, nil)

    ws_msg2 = Soup::Message.new("GET", "ws://127.0.0.1:#{port}/direct-ws")
    ws_conn2 = defer session.websocket_connect_async(ws_msg2, nil, nil, GLib::Priority::DEFAULT, nil)
    ws_conn2.method(:message).connect do |wtype, wdata|
      if wtype == Soup::WebsocketDataType::TEXT
        @direct_ws_reply = wdata.to_s
      end
    end
    ws_conn2.send_text("hello-ws")
    defer RubyRuntime.sleep_async(0.02)
    ws_conn2.close(Soup::WebsocketCloseCode::NORMAL, nil)



    srv.shutdown
  end
end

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



# Create a 70 KB temp file to exercise multi-chunk `wrote_chunk` streaming (> 64 KB buffer)
tmp_file = "/tmp/r2v_rack_sendfile_test.txt"
# @type [Array<String>]
parts = []
pi = 0
while pi < 700
  parts << "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123"
  pi += 1
end
large_payload = parts.join("")
File.write(tmp_file, large_payload)


admin_app = Ruby::RackApp::App.new
admin_app.get("/stats") do |ctx|
  "admin:#{ctx.request.env["SCRIPT_NAME"]}:#{ctx.request.path_info}"
end

app = Ruby::RackApp::App.new
app.headers({ "X-Framework" => "Ruby2Vala" })

app.before do |ctx|
  ctx.set_header("X-App", "RubyRackApp")
end

app.get("/") do |ctx|
  "hello:root"
end

app.get("/users/:id") do |ctx|
  "user:#{ctx.params["id"]}:#{ctx.params["role"]}"
end

app.get("/files/*path") do |ctx|
  "file:#{ctx.params["path"]}"
end

app.get("/header-check") do |ctx|
  tok = ctx.request.header("X-Custom-Token") || "missing"
  "token:#{tok}"
end

app.get("/download") do |ctx|
  ctx.send_file(tmp_file, "text/plain; charset=utf-8")
end

app.get("/events") do |ctx|
  ctx.stream("text/event-stream", 200) do |writer|
    writer.call("data: one\n\n")
    writer.call("data: two\n\n")
  end
end

app.get("/async-events") do |ctx|
  ctx.stream("text/event-stream", 200) do |writer, done|
    writer.call("data: one\n\n")
    await sleep_async(1000)
    writer.call("data: two\n\n")
    done.call
  end
end

app.get("/events") do |ctx|
  ctx.stream("text/event-stream", 200) do |writer, done|
    method(:stream_ticks).begin(writer, done)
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



app.namespace("/api/v1") do
  app.post("/items") do |ctx|
    ctx.json("{\"created\":\"#{ctx.payload}\"}", 201)
  end
end

app.mount("/admin", admin_app)

app.error(404) do |ctx|
  ctx.text("custom-404:#{ctx.request.path_info}", 404)
end

app.ws("/ws") do |ws, req|
  ws.on_message do |msg|
    ws.send_text("echo:#{msg}")
  end
end


server = Ruby::WEBrick::HTTPServer.new(0, "127.0.0.1")
server.mount_rack("/", app)
server.mount_ws("/direct-ws") do |ws, path|
  ws.method(:message).connect do |_,msg|
    ws.send_text("direct:#{path}:#{msg.to_s}")
  end
end

server.start
port = server.port
raise "Expected ephemeral port > 0" if port <= 0

runner = TestRackApp.new
runner.method(:run_checks).begin(server, port)
server.join

File.delete(tmp_file) if File.exist?(tmp_file)

raise "Expected 'hello:root', got '#{runner.root_body}'" if runner.root_body != "hello:root"
raise "Expected X-App == 'RubyRackApp', got '#{runner.root_hdr}'" if runner.root_hdr != "RubyRackApp"
raise "Expected 'user:42:admin', got '#{runner.user_body}'" if runner.user_body != "user:42:admin"
raise "Expected 'file:docs/2026/spec.md', got '#{runner.file_body}'" if runner.file_body != "file:docs/2026/spec.md"
raise "Expected 201, got #{runner.api_status}" if runner.api_status != 201
raise "Expected '{\"created\":\"widget\"}', got '#{runner.api_body}'" if runner.api_body != "{\"created\":\"widget\"}"
raise "Expected 'admin:/admin:/stats', got '#{runner.admin_body}'" if runner.admin_body != "admin:/admin:/stats"
raise "Expected 404, got #{runner.not_found_status}" if runner.not_found_status != 404
raise "Expected 'custom-404:/missing/route', got '#{runner.not_found_body}'" if runner.not_found_body != "custom-404:/missing/route"
raise "Expected 'token:secret-xyz', got '#{runner.lazy_hdr_body}'" if runner.lazy_hdr_body != "token:secret-xyz"
raise "Expected download Content-Length == #{large_payload.length}, got #{runner.download_len}" if runner.download_len != large_payload.length
raise "Expected download body length == #{large_payload.length}, got #{runner.download_body.length}" if runner.download_body.length != large_payload.length
raise "Expected SSE stream body, got '#{runner.stream_body}'" if runner.stream_body != "data: one\n\ndata: two\n\n"
raise "Expected Generator+Enumerable stream 'item:2\\nitem:4\\n', got '#{runner.gen_stream_body}'" if runner.gen_stream_body != "item:2\nitem:4\n"
raise "Expected WebSocket reply 'echo:ping', got '#{runner.ws_reply}'" if runner.ws_reply != "echo:ping"
raise "Expected direct WebSocket reply 'direct:/direct-ws:hello-ws', got '#{runner.direct_ws_reply}'" if runner.direct_ws_reply != "direct:/direct-ws:hello-ws"

puts "test_rack_app OK"
