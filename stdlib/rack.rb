# @namespace Ruby::Rack

# @delegate HandlerFunc
# @namespace Ruby::Rack
# @param env [Hash<String, String>]
# @return [Dynamic]
def handler_func(env); end

# @delegate StreamWriter
# @namespace Ruby::Rack
# @param chunk [String]
# @return [void]
def stream_writer(chunk); end

# @delegate StreamDone
# @namespace Ruby::Rack
# @return [void]
def stream_done; end

# @delegate StreamCallback
# @namespace Ruby::Rack
# @param writer [Ruby::Rack::StreamWriter]
# @param done [Ruby::Rack::StreamDone]
# @return [void]
def stream_callback(writer, done); end


# @delegate WsTextHandler
# @namespace Ruby::Rack
# @param message [String]
# @return [void]
def ws_text_handler(message); end

# @delegate WsCloseHandler
# @namespace Ruby::Rack
# @return [void]
def ws_close_handler; end

# @namespace Ruby::Rack
# @pre-req RubyRuntime::RubyFullObject
module WebSocketConnection
  # @param text [String]
  # @return [void]
  def send_text(text); end

  # @param code [Integer]
  # @param reason [String?]
  # @return [void]
  def close(code = 1000, reason = nil); end

  # @param &block [owned Ruby::Rack::WsTextHandler]
  # @return [void]
  def on_message(&block); end

  # @param &block [owned Ruby::Rack::WsCloseHandler]
  # @return [void]
  def on_close(&block); end
end




# Server-agnostic lazy request provider (implemented by WEBrick::SoupEnvProvider or custom servers)
# @namespace Ruby::Rack
# @pre-req RubyRuntime::ObjectInstance
module EnvProvider
  # @abstract
  # @return [String]
  def request_method
  end

  # @abstract
  # @return [String]
  def path_info
  end

  # @abstract
  # @return [String]
  def query_string
  end

  # @abstract
  # @param name [String]
  # @return [String?]
  def header(name)
  end

  # @abstract
  # @return [String]
  def read_body
  end

  # @abstract
  # @return [Hash<String, String>]
  def materialize_env
  end
end

# @namespace Ruby::Rack
# @pre-req RubyRuntime::ObjectInstance
module Application
  # @abstract
  # @param env [Hash<String, String>]
  # @return [Dynamic]
  def call(env)
  end
end

# @namespace Ruby::Rack
class ProcApp
  include Application

  <<~VALA
    private Ruby.Rack.HandlerFunc _fn;
  VALA

  # @param fn [Ruby::Rack::HandlerFunc]
  def initialize(fn)
    <<~VALA
      this._fn = fn;
    VALA
  end

  # @param env [Hash<String, String>]
  # @return [Dynamic]
  def call(env)
    <<~VALA
      return this._fn (env);
    VALA
  end
end

# @struct
# @namespace Ruby::Rack
class Tuple
  # @return [Integer]
  attr_accessor :status
  # @return [Hash<String, String>]
  attr_accessor :headers
  # @return [Array<String>]
  attr_accessor :body
end

# @namespace Ruby::Rack
class Response < ObjectInstance
  # @return [Integer]
  attr_accessor :status
  # @return [Hash<String, String>]
  attr_accessor :headers
  # @return [Array<String>]
  attr_accessor :body
  # @return [String?]
  attr_accessor :file_path

  <<~VALA
    private Ruby.Rack.StreamCallback? _stream_cb = null;
  VALA

  # @param body [String]
  # @param status [Integer]
  def initialize(body = "", status = 200)
    @status = status
    # @type [Hash<String, String>]
    hdrs = {}
    hdrs["Content-Type"] = "text/plain; charset=utf-8"
    @headers = hdrs
    # @type [Array<String>]
    chunks = []
    chunks << body if body.length > 0
    @body = chunks
    # @type [String?]
    fp = nil
    @file_path = fp
  end


  # @param cb [Ruby::Rack::StreamCallback]
  # @return [void]
  def set_stream_callback(cb)
    <<~VALA
      this._stream_cb = cb;
    VALA
  end

  # @return [Boolean]
  def streaming?
    res = false
    <<~VALA
      res = (this._stream_cb != null);
    VALA
    return res
  end

  # @param writer [Ruby::Rack::StreamWriter]
  # @param done [Ruby::Rack::StreamDone]
  # @return [void]
  def run_stream(writer, done)
    <<~VALA
      if (this._stream_cb != null) {
        this._stream_cb (writer, done);
      }
    VALA
  end



  # @param body [String]
  # @param status [Integer]
  # @param headers [Hash<String, String>]
  # @return [Response]
  def self.with_headers(body, status, headers)
    res = Response.new(body, status)
    headers.each do |k, v|
      res.set_header(k, v)
    end
    return res
  end

  # @param t [Tuple]
  # @return [Response]
  def self.from_tuple(t)
    res = Response.with_headers("", t.status, t.headers)
    if t.body != nil && t.body.is_a?(Array)
      # @type [Array<String>]
      chunks = Gee::List[String] >> t.body.as_object
      chunks.each do |chunk|
        res.write(chunk)
      end
    end
    return res
  end


  # Coerces a dynamic `[status, headers, body]` RbValue tuple into a `Response`
  # @param raw [Dynamic]
  # @return [Response]
  def self.from_rack(raw)
    status = 200
    # @type [Hash<String, String>]
    hdrs = {}
    # @type [Array<String>]
    chunks = []
    <<~VALA
      if (raw != null && raw.as_object () is Gee.List) {
        var _arr = (Gee.List<RubyRuntime.RbValue>) raw.as_object ();
        if (_arr.size >= 1 && _arr.get (0) != null) {
          status = _arr.get (0).to_i ();
        }
        if (_arr.size >= 2 && _arr.get (1) != null && _arr.get (1).as_object () is Gee.Map) {
          var _map_obj = _arr.get (1).as_object ();
          if (((Gee.Map) _map_obj).value_type == typeof (string)) {
            foreach (var _e in ((Gee.Map<string, string>) _map_obj).entries) {
              hdrs.set (_e.key, _e.value ?? "");
            }
          } else {
            foreach (var _e in ((Gee.Map<string, RubyRuntime.RbValue>) _map_obj).entries) {
              hdrs.set (_e.key, _e.value != null ? _e.value.to_s () : "");
            }
          }
        }
        if (_arr.size >= 3 && _arr.get (2) != null) {
          var _b = _arr.get (2);
          if (_b.as_object () is Gee.List) {
            var _list_obj = _b.as_object ();
            if (((Gee.List) _list_obj).element_type == typeof (string)) {
              foreach (var _el in (Gee.List<string>) _list_obj) {
                if (_el != null) chunks.add (_el);
              }
            } else {
              foreach (var _el in (Gee.List<RubyRuntime.RbValue>) _list_obj) {
                if (_el != null) chunks.add (_el.to_s ());
              }
            }
          } else {
            chunks.add (_b.to_s ());
          }
        }
      }
    VALA
    res = Response.with_headers("", status, hdrs)
    res.body = chunks
    return res
  end

  # Coerces either an existing `Response` or a `[status, headers, body]` array into a `Response`
  # @override
  # @param raw [Dynamic]
  # @return [Response]
  def self.coerce(raw)
    if raw != nil && raw.is_a?(Ruby::Rack::Response)
      return Ruby::Rack::Response >> raw.as_instance()
    end
    return Response.from_rack(raw)
  end

  # @param chunk [String]
  # @return [Response]
  def write(chunk)
    @body << chunk
    return self
  end

  # @param key [String]
  # @param val [String]
  # @return [void]
  def set_header(key, val)
    @headers[key] = val
  end

  # @return [Response]
  def finish
    return self
  end

  # @return [String]
  def body_text
    return "" if @body.length == 0
    return @body[0] if @body.length == 1
    return @body.join("")
  end
end

# @namespace Ruby::Rack
class Request < ObjectInstance
  # @return [Hash<String, String>?]
  attr_accessor :lazy_env
  # @return [Ruby::Rack::EnvProvider?]
  attr_accessor :provider
  # @return [String?]
  attr_accessor :cached_body
  # @return [Boolean]
  attr_accessor :body_loaded

  def initialize
    @lazy_env = nil
    @provider = nil
    @cached_body = nil
    @body_loaded = false
  end

  # Creates a Request backed by an eager Rack `env` hash
  # @param env [Hash<String, String>]
  # @return [Request]
  def self.from_env(env)
    req = Request.new
    req.lazy_env = env
    return req
  end

  # Creates a zero-copy Request backed by a lazy server `EnvProvider`
  # @param provider [Ruby::Rack::EnvProvider]
  # @return [Request]
  def self.from_provider(provider)
    req = Request.new
    req.provider = provider
    return req
  end

  # Lazily materializes the Rack `env` hash only when explicitly accessed
  # @return [Hash<String, String>]
  def env
    if @lazy_env != nil
      # @type [Hash<String, String>]
      existing = @lazy_env
      return existing
    end
    if @provider != nil
      # @type [Ruby::Rack::EnvProvider]
      p = @provider
      built = p.materialize_env
      @lazy_env = built
      return built
    end
    # @type [Hash<String, String>]
    empty = {}
    @lazy_env = empty
    return empty
  end

  # @return [String]
  def request_method
    if @lazy_env != nil
      # @type [Hash<String, String>]
      e = @lazy_env
      return e.has_key?("REQUEST_METHOD") ? e["REQUEST_METHOD"] : "GET"
    end
    if @provider != nil
      # @type [Ruby::Rack::EnvProvider]
      p = @provider
      return p.request_method
    end
    return "GET"
  end

  # @return [String]
  def path_info
    if @lazy_env != nil
      # @type [Hash<String, String>]
      e = @lazy_env
      return e.has_key?("PATH_INFO") ? e["PATH_INFO"] : "/"
    end
    if @provider != nil
      # @type [Ruby::Rack::EnvProvider]
      p = @provider
      return p.path_info
    end
    return "/"
  end

  # @return [String]
  def query_string
    if @lazy_env != nil
      # @type [Hash<String, String>]
      e = @lazy_env
      return e.has_key?("QUERY_STRING") ? e["QUERY_STRING"] : ""
    end
    if @provider != nil
      # @type [Ruby::Rack::EnvProvider]
      p = @provider
      return p.query_string
    end
    return ""
  end

  # Looks up a single request header directly without materializing `env`
  # @param name [String]
  # @return [String?]
  def header(name)
    if @lazy_env != nil
      # @type [Hash<String, String>]
      e = @lazy_env
      up = name.upcase.gsub("-", "_")
      return e[up] if e.has_key?(up)
      hk = "HTTP_#{up}"
      return e[hk] if e.has_key?(hk)
      return nil
    end
    if @provider != nil
      # @type [Ruby::Rack::EnvProvider]
      p = @provider
      return p.header(name)
    end
    return nil
  end

  # @return [String]
  def content_type
    ct = header("Content-Type")
    return ct != nil ? ct : ""
  end

  # Lazily reads request body bytes only when accessed
  # @return [String]
  def body
    if @body_loaded
      return @cached_body != nil ? @cached_body : ""
    end
    @body_loaded = true
    if @lazy_env != nil
      # @type [Hash<String, String>]
      e = @lazy_env
      b = e.has_key?("rack.input") ? e["rack.input"] : ""
      @cached_body = b
      return b
    end
    if @provider != nil
      # @type [Ruby::Rack::EnvProvider]
      p = @provider
      b = p.read_body
      @cached_body = b
      return b
    end
    @cached_body = ""
    return ""
  end

  # @return [Boolean]
  def get?
    return request_method == "GET"
  end

  # @return [Boolean]
  def post?
    return request_method == "POST"
  end
end

# Middleware adding/overriding a response header
# @namespace Ruby::Rack
class HeaderMiddleware
  include Application
  # @return [Application]
  attr_accessor :app
  # @return [String]
  attr_accessor :header_name
  # @return [String]
  attr_accessor :header_value

  # @param app [Application]
  # @param header_name [String]
  # @param header_value [String]
  def initialize(app, header_name, header_value)
    @app = app
    @header_name = header_name
    @header_value = header_value
  end

  # @param env [Hash<String, String>]
  # @return [Dynamic]
  def call(env)
    res = Response.coerce(@app.call(env))
    res.set_header(@header_name, @header_value)
    return res
  end
end
