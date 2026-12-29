package "posix"
package "libsoup-3.0"
require "rack"
require "rack_app"
package "stdlib/webrick_native.vala"

# Delegate type for WEBrick WebSocket handlers: `(Soup::WebsocketConnection, String) -> void`
# @delegate WebSocketHandler
# @namespace Ruby::WEBrick
# @param ws [Soup::WebsocketConnection]
# @param path [String]
# @return [void]
def websocket_handler(ws, path); end


# @namespace Ruby::WEBrick
class WebSocketRoute < ObjectInstance
  # @return [String]
  attr_accessor :path

  <<~VALA
    private Ruby.WEBrick.WebSocketHandler _block;
  VALA

  # @param path [String]
  # @param block [Ruby::WEBrick::WebSocketHandler]
  def initialize(path, block)
    @path = path
    <<~VALA
      this._block = block;
    VALA
  end

  # @param srv [Soup::Server]
  # @return [void]
  def attach_to(srv)
    p = @path
    <<~VALA
      var cb = this._block;
      srv.add_websocket_handler (p, null, null, (server, msg, req_path, conn) => {
        if (cb != null) {
          try {
            cb (conn, req_path);
          } catch (GLib.Error _e) {
            conn.close (Soup.WebsocketCloseCode.SERVER_ERROR, _e.message);
          }
        }
      });
    VALA
  end
end

# @namespace Ruby::WEBrick
class SoupWebSocketConnection
  include Ruby::Rack::WebSocketConnection

  <<~VALA
    private Soup.WebsocketConnection _conn;
  VALA

  # @param conn [Soup::WebsocketConnection]
  def initialize(conn)
    <<~VALA
      this._conn = conn;
      Ruby.WEBrick.SoupWebSocketConnection? _self_ref = this;
      this._conn.closed.connect (() => { _self_ref = null; });
    VALA
  end



  # @override
  # @param text [String]
  # @return [void]
  def send_text(text)
    <<~VALA
      if (this._conn != null && this._conn.get_state () == Soup.WebsocketState.OPEN) {
        this._conn.send_text (text);
      }
    VALA
  end

  # @param code [Integer]
  # @param reason [String?]
  # @return [void]
  def close(code = 1000, reason = nil)
    <<~VALA
      if (this._conn != null && this._conn.get_state () == Soup.WebsocketState.OPEN) {
        this._conn.close ((ushort) code, reason);
      }
    VALA
  end

  # @param &block [owned Ruby::Rack::WsTextHandler]
  # @return [void]
  def on_message(&block)
    <<~VALA
      if (this._conn != null && block != null) {
        this._conn.message.connect ((type, data) => {
          if (type == Soup.WebsocketDataType.TEXT && data != null && data.get_data () != null) {
            var str = ((string) data.get_data ()).substring (0, (long) data.get_size ());
            block (str);
          }
        });
      }
    VALA
  end

  # @param &block [owned Ruby::Rack::WsCloseHandler]
  # @return [void]
  def on_close(&block)
    <<~VALA
      if (this._conn != null && block != null) {
        this._conn.closed.connect (() => {
          block ();
        });
      }
    VALA
  end

end


# Lazy zero-copy EnvProvider backed by a Soup.ServerMessage
# @namespace Ruby::WEBrick
class SoupEnvProvider
  include Ruby::Rack::EnvProvider

  # @return [String]
  attr_accessor :req_path

  <<~VALA
    private Soup.ServerMessage _msg;
  VALA

  # @param msg [Soup::ServerMessage]
  # @param req_path [String]
  def initialize(msg, req_path)
    @req_path = req_path
    <<~VALA
      this._msg = msg;
    VALA
  end

  # @return [String]
  def request_method
    res = "GET"
    <<~VALA
      res = this._msg.get_method ();
    VALA
    return res
  end

  # @return [String]
  def path_info
    return @req_path
  end

  # @return [String]
  def query_string
    res = ""
    <<~VALA
      var _uri = this._msg.get_uri ();
      if (_uri != null && _uri.get_query () != null) {
        res = _uri.get_query ();
      }
    VALA
    return res
  end

  # @param name [String]
  # @return [String?]
  def header(name)
    # @type [String?]
    res = nil
    <<~VALA
      res = this._msg.get_request_headers ().get_one (name);
    VALA
    return res
  end

  # @return [String]
  def read_body
    res = ""
    <<~VALA
      var _rb = this._msg.get_request_body ();
      if (_rb != null && _rb.length > 0) {
        res = (string) _rb.flatten ().get_data ();
      }
    VALA
    return res
  end

  # @return [Hash<String, String>]
  def materialize_env
    # @type [Hash<String, String>]
    env = {}
    env["REQUEST_METHOD"] = request_method
    env["PATH_INFO"] = @req_path
    env["SCRIPT_NAME"] = ""
    env["QUERY_STRING"] = query_string
    env["rack.input"] = read_body
    env["rack.url_scheme"] = "http"
    <<~VALA
      this._msg.get_request_headers ().foreach ((k, v) => {
        var up = k.up ().replace ("-", "_");
        if (up == "CONTENT_TYPE" || up == "CONTENT_LENGTH") {
          env.set (up, v);
        } else {
          env.set ("HTTP_" + up, v);
        }
      });
    VALA
    return env
  end
end


# @namespace Ruby::WEBrick
class ProcRoute < ObjectInstance
  # @return [String]
  attr_accessor :path

  <<~VALA
    private Ruby.WEBrick.ProcHandler _block;
  VALA

  # @param path [String]
  # @param block [ProcHandler]
  def initialize(path, block)
    @path = path
    <<~VALA
      this._block = block;
    VALA
  end

  # @param srv [Soup::Server]
  # @return [void]
  def attach_to(srv)
    p = @path
    <<~VALA
      var cb = this._block; srv.add_handler (p, (server, msg, req_path, query) => { var _hdrs = new Gee.HashMap<string, string> (); msg.get_request_headers ().foreach ((k, v) => { _hdrs.set (k, v); }); var _uri = msg.get_uri (); var _q = (_uri != null && _uri.get_query () != null) ? _uri.get_query () : ""; var _rb = msg.get_request_body (); string _bstr = (_rb != null && _rb.length > 0) ? (string) _rb.flatten ().get_data () : ""; var _req = new Ruby.WEBrick.HTTPRequest (msg.get_method (), req_path, _q, _bstr, _hdrs); var _res = new Ruby.WEBrick.HTTPResponse (); if (cb != null) { try { cb (_req, _res); } catch (GLib.Error _e) { _res.status = 500; _res.body = _e.message; } } msg.set_status ((uint) _res.status, null); var _rh = msg.get_response_headers (); foreach (var _e in _res.headers.entries) { _rh.replace (_e.key, _e.value); } msg.set_response (_res.content_type, Soup.MemoryUse.COPY, _res.body.data); });
    VALA
  end
end


# @namespace Ruby::WEBrick
class RackRoute < ObjectInstance
  # @return [String]
  attr_accessor :path
  # @return [Ruby::Rack::Application]
  attr_accessor :app

  # @param path [String]
  # @param app [Ruby::Rack::Application]
  def initialize(path, app)
    @path = path
    @app = app
  end
end


# @namespace Ruby::WEBrick
class HTTPRequest < ObjectInstance
  # @return [String]
  attr_accessor :request_method
  # @return [String]
  attr_accessor :path
  # @return [String]
  attr_accessor :query_string
  # @return [String]
  attr_accessor :body
  # @return [Hash<String, String>]
  attr_accessor :headers

  # @param request_method [String]
  # @param path [String]
  # @param query_string [String]
  # @param body [String]
  # @param headers [Hash<String, String>]
  def initialize(request_method, path, query_string, body, headers)
    @request_method = request_method
    @path = path
    @query_string = query_string
    @body = body
    @headers = headers
  end

  # @return [Hash<String, String>]
  def to_rack_env
    # @type [Hash<String, String>]
    env = {}
    env["REQUEST_METHOD"] = @request_method
    env["PATH_INFO"] = @path
    env["SCRIPT_NAME"] = ""
    env["QUERY_STRING"] = @query_string
    env["rack.input"] = @body
    env["rack.url_scheme"] = "http"
    @headers.each do |k, v|
      up = k.upcase.gsub("-", "_")
      if up == "CONTENT_TYPE" || up == "CONTENT_LENGTH"
        env[up] = v
      else
        env["HTTP_#{up}"] = v
      end
    end
    return env
  end
end

# @namespace Ruby::WEBrick
class HTTPResponse < ObjectInstance
  # @type [Integer]
  attr_accessor :status
  # @type [String]
  attr_accessor :content_type
  # @type [String]
  attr_accessor :body
  # @type [Hash<String, String>]
  attr_accessor :headers

  def initialize
    @status = 200
    @content_type = "text/plain; charset=utf-8"
    @body = ""
    # @type [Hash<String, String>]
    hdrs = {}
    @headers = hdrs
  end

  # @param key [String]
  # @param val [String]
  # @return [void]
  def []=(key, val)
    @headers[key] = val
    @content_type = val if key.downcase == "content-type"
  end

  # @param key [String]
  # @return [String?]
  def [](key)
    return @headers.has_key?(key) ? @headers[key] : nil
  end
end

# @delegate ProcHandler
# @namespace Ruby::WEBrick
# @param req [Ruby::WEBrick::HTTPRequest]
# @param res [Ruby::WEBrick::HTTPResponse]
# @return [void]
def proc_handler(req, res); end


# @namespace Ruby::WEBrick
class HTTPServer < RubyFullObject
  # @return [Integer]
  attr_accessor :port
  # @return [String]
  attr_accessor :bind_address
  # @return [Soup::Server?]
  attr_accessor :soup_server
  # @return [GLib.MainLoop?]
  attr_accessor :main_loop
  # @return [Boolean]
  attr_accessor :running
  # @return [Array<ProcRoute>]
  attr_accessor :proc_routes
  # @return [Array<RackRoute>]
  attr_accessor :rack_routes
  # @return [Array<Integer>]
  attr_accessor :worker_pids
  # @return [Array<WebSocketRoute>]
  attr_accessor :ws_routes


  # @param port [Integer]
  # @param bind_address [String]
  def initialize(port = 8080, bind_address = "127.0.0.1")
    @port = port
    @bind_address = bind_address
    @soup_server = nil
    @main_loop = nil
    @running = false
    # @type [Array<ProcRoute>]
    pr = []
    @proc_routes = pr
    # @type [Array<RackRoute>]
    rr = []
    @rack_routes = rr
    # @type [Array<Integer>]
    wp = []
    @worker_pids = wp
    # @type [Array<WebSocketRoute>]
    wr = []
    @ws_routes = wr

  end

  # Mounts a WebSocket handler at `path`
  # @param path [String]
  # @param &block [Ruby::WEBrick::WebSocketHandler]
  # @return [void]
  def mount_ws(path, &block)
    return if block == nil
    route = WebSocketRoute.new(path, block)
    @ws_routes << route
    if @soup_server != nil
      # @type [Soup::Server]
      srv = @soup_server
      route.attach_to(srv)
    end
  end


  # Attaches a single RackRoute onto `srv` with lazy request dispatch and 3-tier response delivery
  # @param srv [Soup::Server]
  # @param route [RackRoute]
  # @return [void]
  def bind_rack_route(srv, route)
    path = route.path
    target = route.app
    <<~VALA
      if (target is Ruby.RackApp.App) {
       var _rapp = (Ruby.RackApp.App) target;
       foreach (var _wsr in _rapp.ws_routes) {
         string _wspath = (path == "/" || path == "") ? _wsr.path : (path + _wsr.path);
         var _cur_wsr = _wsr;
         srv.add_websocket_handler (_wspath, null, null, (_ws_srv, _ws_msg, _ws_req_path, _conn) => {
           var _ws_provider = new Ruby.WEBrick.SoupEnvProvider (_ws_msg, _ws_req_path);
           var _ws_rreq = Ruby.Rack.Request.from_provider (_ws_provider);
           var _ws_wrap = new Ruby.WEBrick.SoupWebSocketConnection (_conn);
           _cur_wsr.invoke (_ws_wrap, _ws_rreq);
         });
       }
      }

      srv.add_handler (path, (server, msg, req_path, query) => {
       try {
         var _provider = new Ruby.WEBrick.SoupEnvProvider (msg, req_path);
         var _rreq = Ruby.Rack.Request.from_provider (_provider);
         RubyRuntime.RbValue _raw_res;
         if (target is Ruby.RackApp.App) {
           _raw_res = ((Ruby.RackApp.App) target).call_request (_rreq);
         } else {
           _raw_res = target.call (_rreq.env ());
         }
 
          var _rres = Ruby.Rack.Response.coerce (_raw_res);
          msg.set_status ((uint) _rres.status, null);
          var _rh = msg.get_response_headers ();
          string _ctype = "text/plain; charset=utf-8";
          foreach (var _e in _rres.headers.entries) {
            if (_e.key.down () == "content-type") {
              _ctype = _e.value;
            } else {
              _rh.replace (_e.key, _e.value);
            }
          }

          // Tier 2: Fixed-length streaming from disk (`ctx.send_file`)
          if (_rres.file_path != null) {
            var _file = GLib.File.new_for_path (_rres.file_path);
            var _info = _file.query_info (GLib.FileAttribute.STANDARD_SIZE, GLib.FileQueryInfoFlags.NONE);
            int64 _fsize = _info.get_size ();
            _rh.replace ("Content-Type", _ctype);
            _rh.set_encoding (Soup.Encoding.CONTENT_LENGTH);
            _rh.set_content_length ((int64) _fsize);
            var _stream = _file.read ();
            var _rbody = msg.get_response_body ();
            msg.pause ();
            ulong _sig_id = 0;
            _sig_id = msg.wrote_chunk.connect (() => {
              try {
                uint8[] _buf = new uint8[65536];
                ssize_t _n = _stream.read (_buf);
                if (_n > 0) {
                  _buf.length = (int) _n;
                  _rbody.append_take ((owned) _buf);
                  msg.unpause ();
                } else {
                  _stream.close ();
                  _rbody.complete ();
                  msg.disconnect (_sig_id);
                  msg.unpause ();
                }
              } catch (GLib.Error _fe) {
                _rbody.complete ();
                msg.disconnect (_sig_id);
                msg.unpause ();
              }
            });
            uint8[] _first_buf = new uint8[65536];
            ssize_t _first_n = _stream.read (_first_buf);
            if (_first_n > 0) {
              _first_buf.length = (int) _first_n;
              _rbody.append_take ((owned) _first_buf);
            } else {
              _stream.close ();
              _rbody.complete ();
              msg.disconnect (_sig_id);
            }
            msg.unpause ();
            return;
          }

         // Tier 3: Progressive keep-alive chunked streaming (`ctx.stream { |writer, done| ... }`)
         if (_rres.is_streaming ()) {
           _rh.replace ("Content-Type", _ctype);
           _rh.set_encoding (Soup.Encoding.CHUNKED);
           var _rbody = msg.get_response_body ();
           bool _closed = false;
           msg.finished.connect (() => { _closed = true; });
           msg.pause ();
           _rres.run_stream ((chunk) => {
             if (!_closed && chunk != null && chunk.length > 0) {
               uint8[] _cdata = chunk.data;
               _rbody.append_take ((owned) _cdata);
               msg.unpause ();
             }
           }, () => {
             if (!_closed) {
               _rbody.complete ();
               msg.unpause ();
             }
           });
           return;
         }



          // Tier 1: Fast buffered response
          var _btext = _rres.body_text ();
          msg.set_response (_ctype, Soup.MemoryUse.COPY, _btext.data);
        } catch (GLib.Error _err) {
          msg.set_status (500, null);
          msg.set_response ("text/plain", Soup.MemoryUse.COPY, _err.message.data);
        }
      });
    VALA
  end


  # Attaches all registered routes onto `srv`
  # @param srv [Soup::Server]
  # @return [void]
  def attach_routes(srv)
    pi = 0
    while pi < @proc_routes.length
      @proc_routes[pi].attach_to(srv)
      pi += 1
    end
    ri = 0
    while ri < @rack_routes.length
      bind_rack_route(srv, @rack_routes[ri])
      ri += 1
    end
    wi = 0
    while wi < @ws_routes.length
      @ws_routes[wi].attach_to(srv)
      wi += 1
    end
  end



  # Mounts a WEBrick proc handler at `path`
  # @param path [String]
  # @param &block [ProcHandler]
  # @return [void]
  def mount_proc(path, &block)
    return if block == nil
    route = ProcRoute.new(path, block)
    @proc_routes << route
    if @soup_server != nil
      # @type [Soup::Server]
      srv = @soup_server
      route.attach_to(srv)
    end
  end

  # Mounts any Rack Application or inline Rack block/Proc (`{ |env| Rack::Response.new(...) }`) at `path`
  # @param path [String]
  # @param app [Ruby::Rack::Application?]
  # @param &block [Ruby::Rack::HandlerFunc?]
  # @return [void]
  def mount_rack(path, app = nil, &block)
    # @type [Ruby::Rack::Application?]
    target = app
    if target == nil && block != nil
      target = Ruby::Rack::ProcApp.new(block)
    end
    return if target == nil
    # @type [Ruby::Rack::Application]
    valid_target = target
    route = RackRoute.new(path, valid_target)
    @rack_routes << route
    if @soup_server != nil
      # @type [Soup::Server]
      srv = @soup_server
      bind_rack_route(srv, route)
    end
  end

  # Starts listening non-blockingly in single-process mode (resolving ephemeral port when port == 0)
  # @param loop [GLib.MainLoop?]
  # @return [void]
  def start(loop = nil)
    return if @running
    srv = Soup::Server.new("server-header", "ruby2vala-webrick/1.0")
    @soup_server = srv
    attach_routes(srv)
    bound_port = @port
    <<~VALA
      var _inet = new GLib.InetAddress.from_string (this._bind_address); var _saddr = new GLib.InetSocketAddress (_inet, (uint16) this._port); srv.listen (_saddr, 0); var _uris = srv.get_uris (); if (_uris.length () > 0) { bound_port = (int64) _uris.data.get_port (); }
    VALA
    @port = bound_port
    @main_loop = loop != nil ? loop : GLib::MainLoop.new
    @running = true
  end

  # Runs the single-process event loop until `shutdown` is called
  # @return [void]
  def join
    # @type [GLib.MainLoop?]
    ml = @main_loop
    ml.run if ml != nil && @running
  end

  # Stops the single-process Soup.Server and quits the event loop
  # @return [void]
  def shutdown
    return if !@running
    @running = false
    if @soup_server != nil
      # @type [Soup::Server]
      srv = @soup_server
      srv.disconnect
    end
    # @type [GLib.MainLoop?]
    ml = @main_loop
    ml.quit if ml != nil
  end
  
  # Starts `workers` pre-forked processes before creating any Soup.Server or MainLoop
  # @param workers [Integer]
  # @return [void]
  def start_workers(workers = 4)
    return if @running
    @running = true
    pids = @worker_pids
    addr_str = @bind_address
    port_num = @port
    <<~VALA
      int n_workers = (int) (workers > 0 ? workers : 1); for (int w = 0; w < n_workers; w++) { Posix.pid_t pid = Posix.fork (); if (pid == 0) { var sock = Ruby.WEBrick.NativeSocket.create_reuseport (addr_str, port_num); var child_srv = new Soup.Server ("server-header", "ruby2vala-webrick/1.0"); this.attach_routes (child_srv); child_srv.listen_socket (sock, 0); var loop = new GLib.MainLoop (); GLib.Unix.signal_add (Posix.Signal.INT, () => { loop.quit (); return false; }); GLib.Unix.signal_add (Posix.Signal.TERM, () => { loop.quit (); return false; }); loop.run (); child_srv.disconnect (); sock.close (); Posix.exit (0); } else if (pid > 0) { pids.add ((int64) pid); } }
    VALA
  end



  # Supervises forked worker processes until SIGINT/SIGTERM, then terminates and reaps all workers
  # @return [void]
  def join_workers
    pids = @worker_pids
    <<~VALA
      if (pids.size > 0) { var sup_loop = new GLib.MainLoop (); GLib.Unix.signal_add (Posix.Signal.INT, () => { foreach (var cpid in pids) { Posix.kill ((Posix.pid_t) cpid, Posix.Signal.TERM); } sup_loop.quit (); return false; }); GLib.Unix.signal_add (Posix.Signal.TERM, () => { foreach (var cpid in pids) { Posix.kill ((Posix.pid_t) cpid, Posix.Signal.TERM); } sup_loop.quit (); return false; }); sup_loop.run (); foreach (var cpid in pids) { int st = 0; Posix.waitpid ((Posix.pid_t) cpid, out st, 0); } pids.clear (); }
    VALA
    @running = false
  end

  # Terminates and reaps all forked worker processes immediately
  # @return [void]
  def stop_workers
    pids = @worker_pids
    <<~VALA
      foreach (var cpid in pids) { Posix.kill ((Posix.pid_t) cpid, Posix.Signal.TERM); int st = 0; Posix.waitpid ((Posix.pid_t) cpid, out st, 0); } pids.clear ();
    VALA
    @running = false
  end
end

