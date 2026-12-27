package "stdlib/rack_application.vala"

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
    <<~VALA
      if (t.body != null && t.body.as_object () is Gee.List) { foreach (var _chunk in (Gee.List<string>) t.body.as_object ()) { res.write (_chunk); } }
    VALA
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
      if (raw != null && raw.as_object () is Gee.List) { var _arr = (Gee.List<RubyRuntime.RbValue>) raw.as_object (); if (_arr.size >= 1 && _arr.get (0) != null) { status = _arr.get (0).to_i (); } if (_arr.size >= 2 && _arr.get (1) != null && _arr.get (1).as_object () is Gee.Map) { var _map_obj = _arr.get (1).as_object (); if (((Gee.Map) _map_obj).value_type == typeof (string)) { foreach (var _e in ((Gee.Map<string, string>) _map_obj).entries) { hdrs.set (_e.key, _e.value ?? ""); } } else { foreach (var _e in ((Gee.Map<string, RubyRuntime.RbValue>) _map_obj).entries) { hdrs.set (_e.key, _e.value != null ? _e.value.to_s () : ""); } } } if (_arr.size >= 3 && _arr.get (2) != null) { var _b = _arr.get (2); if (_b.as_object () is Gee.List) { var _list_obj = _b.as_object (); if (((Gee.List) _list_obj).element_type == typeof (string)) { foreach (var _el in (Gee.List<string>) _list_obj) { if (_el != null) chunks.add (_el); } } else { foreach (var _el in (Gee.List<RubyRuntime.RbValue>) _list_obj) { if (_el != null) chunks.add (_el.to_s ()); } } } else { chunks.add (_b.to_s ()); } } }
    VALA
    res = Response.with_headers("", status, hdrs)
    <<~VALA
      res.body = chunks;
    VALA
    return res
  end


  # Coerces either an existing `Response` or a `[status, headers, body]` array into a `Response`
  # @override
  # @param raw [Dynamic]
  # @return [Response]
  def self.coerce(raw)
    # @type [Response?]
    existing = nil
    <<~VALA
      if (raw != null && raw.as_instance () is Ruby.Rack.Response) { existing = (Ruby.Rack.Response) raw.as_instance (); }
    VALA
    return existing if existing != nil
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
    res = ""
    <<~VALA
      var _sb = new GLib.StringBuilder (); foreach (var _c in this._body) { _sb.append (_c); } res = _sb.str;
    VALA
    return res
  end

end

# @namespace Ruby::Rack
class Request < ObjectInstance
  # @return [Hash<String, String>]
  attr_accessor :env

  # @param env [Hash<String, String>]
  def initialize(env)
    @env = env
  end

  # @return [String]
  def request_method
    return @env.has_key?("REQUEST_METHOD") ? @env["REQUEST_METHOD"] : "GET"
  end

  # @return [String]
  def path_info
    return @env.has_key?("PATH_INFO") ? @env["PATH_INFO"] : "/"
  end

  # @return [String]
  def query_string
    return @env.has_key?("QUERY_STRING") ? @env["QUERY_STRING"] : ""
  end

  # @return [String]
  def content_type
    return @env.has_key?("CONTENT_TYPE") ? @env["CONTENT_TYPE"] : ""
  end

  # @return [String]
  def body
    return @env.has_key?("rack.input") ? @env["rack.input"] : ""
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

=begin
# @namespace Ruby::Rack
# @prerequisite RubyRuntime::ObjectInstance
module Application
  # @abstract
  # @param env [Hash<String, String>]
  # @return [Response]
  def call(env)
  end
end
=end


# Middleware adding/overriding a response header
# @namespace Ruby::Rack
class HeaderMiddleware < ObjectInstance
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
