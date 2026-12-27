package "libsoup-3.0"
require "rack"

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
  # @return [Soup::Server]
  attr_accessor :soup_server
  # @return [GLib.MainLoop?]
  attr_accessor :main_loop
  # @return [Boolean]
  attr_accessor :running

  # @param port [Integer]
  # @param bind_address [String]
  def initialize(port = 8080, bind_address = "127.0.0.1")
    @port = port
    @bind_address = bind_address
    @soup_server = Soup::Server.new("server-header", "ruby2vala-webrick/1.0")
    @main_loop = nil
    @running = false
  end

  # Mounts a WEBrick proc handler at `path`
  # @param path [String]
  # @param &block [ProcHandler]
  # @return [void]
  def mount_proc(path, &block)
    <<~VALA
      this._soup_server.add_handler (path, (server, msg, req_path, query) => { var _hdrs = new Gee.HashMap<string, string> (); msg.get_request_headers ().foreach ((k, v) => { _hdrs.set (k, v); }); var _uri = msg.get_uri (); var _q = (_uri != null && _uri.get_query () != null) ? _uri.get_query () : ""; var _rb = msg.get_request_body (); string _bstr = (_rb != null && _rb.length > 0) ? (string) _rb.flatten ().get_data () : ""; var _req = new Ruby.WEBrick.HTTPRequest (msg.get_method (), req_path, _q, _bstr, _hdrs); var _res = new Ruby.WEBrick.HTTPResponse (); if (block != null) { try { block (_req, _res); } catch (GLib.Error _e) { _res.status = 500; _res.body = _e.message; } } msg.set_status ((uint) _res.status, null); var _rh = msg.get_response_headers (); foreach (var _e in _res.headers.entries) { _rh.replace (_e.key, _e.value); } msg.set_response (_res.content_type, Soup.MemoryUse.COPY, _res.body.data); });
    VALA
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
    <<~VALA
      this._soup_server.add_handler (path, (server, msg, req_path, query) => { var _hdrs = new Gee.HashMap<string, string> (); msg.get_request_headers ().foreach ((k, v) => { _hdrs.set (k, v); }); var _uri = msg.get_uri (); var _q = (_uri != null && _uri.get_query () != null) ? _uri.get_query () : ""; var _rb = msg.get_request_body (); string _bstr = (_rb != null && _rb.length > 0) ? (string) _rb.flatten ().get_data () : ""; var _req = new Ruby.WEBrick.HTTPRequest (msg.get_method (), req_path, _q, _bstr, _hdrs); var _env = _req.to_rack_env (); try { var _rres = Ruby.Rack.Response.coerce (target.call (_env)); msg.set_status ((uint) _rres.status, null); var _rh = msg.get_response_headers (); string _ctype = "text/plain; charset=utf-8"; foreach (var _e in _rres.headers.entries) { if (_e.key.down () == "content-type") { _ctype = _e.value; } else { _rh.replace (_e.key, _e.value); } } var _btext = _rres.body_text (); msg.set_response (_ctype, Soup.MemoryUse.COPY, _btext.data); } catch (GLib.Error _err) { msg.set_status (500, null); msg.set_response ("text/plain", Soup.MemoryUse.COPY, _err.message.data); } });
    VALA
  end


  # Starts listening non-blockingly (resolving ephemeral port when port == 0)
  # @param loop [GLib.MainLoop?]
  # @return [void]
  def start(loop = nil)
    return if @running
    bound_port = @port
    <<~VALA
      var _inet = new GLib.InetAddress.from_string (this._bind_address); var _saddr = new GLib.InetSocketAddress (_inet, (uint16) this._port); this._soup_server.listen (_saddr, 0); var _uris = this._soup_server.get_uris (); if (_uris.length () > 0) { bound_port = (int64) _uris.data.get_port (); }
    VALA
    @port = bound_port
    @main_loop = loop != nil ? loop : GLib::MainLoop.new
    @running = true
  end

  # Runs the event loop until `shutdown` is called
  # @return [void]
  def join
    # @type [GLib.MainLoop?]
    ml = @main_loop
    ml.run if ml != nil && @running
  end

  # Stops the Soup.Server and quits the event loop
  # @return [void]
  def shutdown
    return if !@running
    @running = false
    @soup_server.disconnect
    # @type [GLib.MainLoop?]
    ml = @main_loop
    ml.quit if ml != nil
  end
end
