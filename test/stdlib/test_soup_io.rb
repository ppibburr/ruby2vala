require "soup_io"
require "file"
require "stringio"

# Polymorphic writer accepting ANY `Ruby::GenericWritable` (`File`, `StringIO`, `SoupMessageIO`, `SoupMessageSocket`, `SoupWebsocketSocket`)
# @param target [Ruby::GenericWritable]
# @param lines [Array<String>]
# @return [void]
def write_report(target, lines)
  i = 0
  while i < lines.length
    target.puts(lines[i])
    i += 1
  end
  target.flush
end

class SoupIOTestRunner < GLib::Object
  # @type [String]
  attr_accessor :http_reply
  # @type [String]
  attr_accessor :sock_reply
  # @type [String]
  attr_accessor :ws_reply

  def initialize
    @http_reply = ""
    @sock_reply = ""
    @ws_reply = ""
  end

  # @param srv [Soup::Server]
  # @return [Integer]
  def start_server(srv)
    port = 0
    <<~'VALA'
      srv.add_handler ("/report", (server, msg, path, query) => {
        try {
          var io = Ruby.SoupMessageIO.for_server (msg, 0);
          var lines = new Gee.ArrayList<string> ();
          lines.add ("http:line1");
          lines.add ("http:line2");
          write_report (io, lines);
          msg.get_response_headers ().replace ("Content-Type", "text/plain; charset=utf-8");
          msg.set_status (200, null);
        } catch (GLib.Error _e) {
          msg.set_status (500, null);
        }
      });
      srv.add_handler ("/echo-sock", (server, msg, path, query) => {
        try {
          var sock = new Ruby.SoupMessageSocket (msg, 0, 0);
          var l1 = (sock.gets () ?? "").strip ();
          var l2 = (sock.gets () ?? "").strip ();
          var lines = new Gee.ArrayList<string> ();
          lines.add ("sock:" + l1);
          lines.add ("sock:" + l2);
          write_report (sock, lines);
          msg.set_status (200, null);
        } catch (GLib.Error _e) {
          msg.set_status (500, null);
        }
      });
      srv.add_websocket_handler ("/ws", null, null, (server, msg, path, conn) => {
        var ws_sock = new Ruby.SoupWebsocketSocket (conn);
        ws_sock.on_message ((incoming) => {
          try {
            var lines = new Gee.ArrayList<string> ();
            lines.add ("ws:" + incoming.strip ());
            write_report (ws_sock, lines);
          } catch (GLib.Error _e) {}
        });
      });
      var inet = new GLib.InetAddress.from_string ("127.0.0.1");
      var saddr = new GLib.InetSocketAddress (inet, 0);
      try { srv.listen (saddr, 0); } catch (GLib.Error _e) {}
      var uris = srv.get_uris ();
      if (uris.length () > 0) port = (int64) uris.data.get_port ();
    VALA
    return port
  end

  # @async
  # @param srv [Soup::Server]
  # @param port [Integer]
  # @param loop [GLib.MainLoop]
  # @return [void]
  def run_test(srv, port, loop)
    defer RubyRuntime.sleep_async(0.01)
    session = Soup::Session.new

    msg = Soup::Message.new("GET", "http://127.0.0.1:#{port}/report")
    res_bytes = defer session.send_and_read_async(msg, GLib::Priority::DEFAULT, nil)
    @http_reply = res_bytes.to_s

    sock_msg = Soup::Message.new("POST", "http://127.0.0.1:#{port}/echo-sock")
    client_io = Ruby::SoupMessageIO.for_client(sock_msg, 0)
    client_io.puts("req1")
    client_io.puts("req2")
    client_io.flush_with_type("text/plain")
    sock_bytes = defer session.send_and_read_async(sock_msg, GLib::Priority::DEFAULT, nil)
    @sock_reply = sock_bytes.to_s

    ws_msg = Soup::Message.new("GET", "ws://127.0.0.1:#{port}/ws")
    ws_conn = defer session.websocket_connect_async(ws_msg, nil, nil, GLib::Priority::DEFAULT, nil)
    ws_conn.method(:message).connect do |wtype, wdata|
      if wtype == Soup::WebsocketDataType::TEXT
        @ws_reply = wdata.to_s
      end
    end
    ws_conn.send_text("ping")
    defer RubyRuntime.sleep_async(0.02)
    ws_conn.close(Soup::WebsocketCloseCode::NORMAL, nil)

    srv.disconnect
    loop.quit
  end
end

# @type [Array<String>]
sample_lines = ["alpha", "beta"]
sio = Ruby::StringIO.new
write_report(sio, sample_lines)
raise "StringIO GenericWritable mismatch: #{sio.string}" if sio.string != "alpha\nbeta\n"

tmp = "/tmp/r2v_test_soup_io.txt"
f = Ruby::File.new(tmp, "w")
write_report(f, sample_lines)
f.close
f_content = Ruby::File.read(tmp)
Ruby::File.delete(tmp)
raise "File GenericWritable mismatch: #{f_content}" if f_content != "alpha\nbeta\n"

loop = GLib::MainLoop.new
srv = Soup::Server.new("server-header", "test-soup-io/1.0")
tester = SoupIOTestRunner.new
bound_port = tester.start_server(srv)
tester.method(:run_test).begin(srv, bound_port, loop)
loop.run

raise "SoupMessageIO mismatch: #{tester.http_reply}" if tester.http_reply != "http:line1\nhttp:line2\n"
raise "SoupMessageSocket mismatch: #{tester.sock_reply}" if tester.sock_reply != "sock:req1\nsock:req2\n"
raise "SoupWebsocketSocket mismatch: #{tester.ws_reply}" if tester.ws_reply != "ws:ping\n"
puts "test_soup_io OK"
