require "rack"

# Delegate type for route & error handlers: `(Context) -> Dynamic` (String, Response, or [status, headers, body])
# @delegate RouteHandler
# @namespace Ruby::RackApp
# @param ctx [Ruby::RackApp::Context]
# @return [Dynamic]
def route_handler(ctx); end

# Delegate type for `before` hooks: `(Context) -> void`
# @delegate BeforeHook
# @namespace Ruby::RackApp
# @param ctx [Ruby::RackApp::Context]
# @return [void]
def before_hook(ctx); end

# Delegate type for WebSocket handlers: `(Ruby::Rack::WebSocketConnection, Ruby::Rack::Request) -> void`
# @delegate WsHandler
# @namespace Ruby::RackApp
# @param ws [Ruby::Rack::WebSocketConnection]
# @param req [Ruby::Rack::Request]
# @return [void]
def ws_handler(ws, req); end

# @namespace Ruby::RackApp
class WsRoute < ObjectInstance
  # @return [String]
  attr_accessor :path

  <<~VALA
    private Ruby.RackApp.WsHandler _handler;
  VALA

  # @param path [String]
  # @param handler [Ruby::RackApp::WsHandler]
  def initialize(path, handler)
    @path = path
    <<~VALA
      this._handler = handler;
    VALA
  end

  # @param ws [Ruby::Rack::WebSocketConnection]
  # @param req [Ruby::Rack::Request]
  # @return [void]
  def invoke(ws, req)
    <<~VALA
      if (this._handler != null) {
        this._handler (ws, req);
      }
    VALA
  end
end



# Wrapper holding a `RouteHandler` delegate so it can be stored in `Gee.HashMap`
# @namespace Ruby::RackApp
class RouteEntry < ObjectInstance
  <<~VALA
    private Ruby.RackApp.RouteHandler _handler;
  VALA

  # @param handler [Ruby::RackApp::RouteHandler]
  def initialize(handler)
    <<~VALA
      this._handler = handler;
    VALA
  end

  # @param ctx [Ruby::RackApp::Context]
  # @return [Dynamic]
  def invoke(ctx)
    <<~VALA
      return this._handler (ctx);
    VALA
  end
end

# Wrapper holding a `BeforeHook` delegate so it can be stored in `Gee.ArrayList`
# @namespace Ruby::RackApp
class HookEntry < ObjectInstance
  <<~VALA
    private Ruby.RackApp.BeforeHook _hook;
  VALA

  # @param hook [Ruby::RackApp::BeforeHook]
  def initialize(hook)
    <<~VALA
      this._hook = hook;
    VALA
  end

  # @param ctx [Ruby::RackApp::Context]
  # @return [void]
  def invoke(ctx)
    <<~VALA
      this._hook (ctx);
    VALA
  end
end


# Request-scoped execution context passed into route handlers, `before` hooks, and `error` blocks
# @namespace Ruby::RackApp
class Context < ObjectInstance
  # @return [Ruby::Rack::Request]
  attr_accessor :request
  # @return [Ruby::Rack::Response]
  attr_accessor :response
  # @return [Hash<String, String>]
  attr_accessor :params

  # @param req [Ruby::Rack::Request]
  # @param res [Ruby::Rack::Response]
  # @param params [Hash<String, String>]
  def initialize(req, res, params)
    @request = req
    @response = res
    @params = params
  end

  # Lazily reads request body payload only when accessed
  # @return [String]
  def payload
    return @request.body
  end

  # Sets or reads the HTTP status code on the response
  # @param code [Integer?]
  # @return [Integer]
  def status(code = nil)
    @response.status = code if code != nil
    return @response.status
  end

  # Sets a response header
  # @param key [String]
  # @param val [String]
  # @return [void]
  def set_header(key, val)
    @response.set_header(key, val)
  end

  # Sets Content-Type and returns a JSON string body
  # @param body [String]
  # @param code [Integer]
  # @return [Ruby::Rack::Response]
  def json(body, code = 200)
    @response.status = code
    @response.set_header("Content-Type", "application/json; charset=utf-8")
    # @type [Array<String>]
    chunks = []
    chunks << body if body.length > 0
    @response.body = chunks
    return @response
  end

  # Sets Content-Type and returns a plain-text response
  # @param body [String]
  # @param code [Integer]
  # @return [Ruby::Rack::Response]
  def text(body, code = 200)
    @response.status = code
    @response.set_header("Content-Type", "text/plain; charset=utf-8")
    # @type [Array<String>]
    chunks = []
    chunks << body if body.length > 0
    @response.body = chunks
    return @response
  end

  # Sets Content-Type and returns an HTML response
  # @param body [String]
  # @param code [Integer]
  # @return [Ruby::Rack::Response]
  def html(body, code = 200)
    @response.status = code
    @response.set_header("Content-Type", "text/html; charset=utf-8")
    # @type [Array<String>]
    chunks = []
    chunks << body if body.length > 0
    @response.body = chunks
    return @response
  end

  # Issues an HTTP redirect (default 302)
  # @param location [String]
  # @param code [Integer]
  # @return [Ruby::Rack::Response]
  def redirect(location, code = 302)
    @response.status = code
    @response.set_header("Location", location)
    return @response
  end

  # Streams a file from disk with exact Content-Length and constant memory
  # @param path [String]
  # @param content_type [String]
  # @param code [Integer]
  # @return [Ruby::Rack::Response]
  def send_file(path, content_type = "application/octet-stream", code = 200)
    @response.status = code
    @response.set_header("Content-Type", content_type)
    @response.file_path = path
    return @response
  end

  # Streams chunks progressively using HTTP chunked transfer encoding
  # @param content_type [String]
  # @param code [Integer]
  # @param &block [Ruby::Rack::StreamCallback]
  # @return [Ruby::Rack::Response]
  def stream(content_type = "text/plain; charset=utf-8", code = 200, &block)
    @response.status = code
    @response.set_header("Content-Type", content_type)
    @response.set_stream_callback(block)
    return @response
  end
end


# Internal radix-tree node supporting static, `:param`, and `*wildcard` path segments
# @namespace Ruby::RackApp
class RadixNode < ObjectInstance
  # @return [String]
  attr_accessor :segment
  # @return [Hash<String, RadixNode>]
  attr_accessor :static_children
  # @return [Ruby::RackApp::RadixNode?]
  attr_accessor :param_child
  # @return [String]
  attr_accessor :param_name
  # @return [Ruby::RackApp::RadixNode?]
  attr_accessor :wildcard_child
  # @return [String]
  attr_accessor :wildcard_name
  # @return [Hash<String, RouteEntry>]
  attr_accessor :handlers

  # @param segment [String]
  def initialize(segment = "")
    @segment = segment
    # @type [Hash<String, RadixNode>]
    sc = {}
    @static_children = sc
    @param_child = nil
    @param_name = ""
    @wildcard_child = nil
    @wildcard_name = ""
    # @type [Hash<String, RouteEntry>]
    hs = {}
    @handlers = hs
  end
end

# Matched route result from RadixRouter#lookup
# @namespace Ruby::RackApp
class RouteMatch < ObjectInstance
  # @return [Ruby::RackApp::RouteEntry?]
  attr_accessor :entry
  # @return [Hash<String, String>]
  attr_accessor :params
  # @return [Boolean]
  attr_accessor :path_matched

  # @param entry [Ruby::RackApp::RouteEntry?]
  # @param params [Hash<String, String>]
  # @param path_matched [Boolean]
  def initialize(entry, params, path_matched)
    @entry = entry
    @params = params
    @path_matched = path_matched
  end
end

# O(segments) radix-tree router for HTTP method + path dispatch
# @namespace Ruby::RackApp
class RadixRouter < ObjectInstance
  # @return [Ruby::RackApp::RadixNode]
  attr_accessor :root

  def initialize
    @root = RadixNode.new("")
  end

  # Splits a URL path into normalized non-empty segments
  # @param path [String]
  # @return [Array<String>]
  def self.split_segments(path)
    # @type [Array<String>]
    out = []
    parts = path.split("/")
    i = 0
    while i < parts.length
      seg = parts[i].strip
      out << seg if seg.length > 0
      i += 1
    end
    return out
  end

  # Inserts `handler` for `http_method` and `pattern` (e.g. "/users/:id/posts/*rest")
  # @param http_method [String]
  # @param pattern [String]
  # @param handler [Ruby::RackApp::RouteHandler]
  # @return [void]
  def insert(http_method, pattern, handler)
    segs = RadixRouter.split_segments(pattern)
    # @type [Ruby::RackApp::RadixNode]
    cur = @root
    i = 0
    while i < segs.length
      seg = segs[i]
      if seg.start_with?("*")
        wname = seg.length > 1 ? seg[1, seg.length - 1] : "splat"
        if cur.wildcard_child == nil
          cur.wildcard_child = RadixNode.new(seg)
        end
        # @type [Ruby::RackApp::RadixNode]
        wc = cur.wildcard_child
        wc.wildcard_name = wname
        cur = wc
        break
      elsif seg.start_with?(":")
        pname = seg[1, seg.length - 1]
        if cur.param_child == nil
          cur.param_child = RadixNode.new(seg)
        end
        # @type [Ruby::RackApp::RadixNode]
        pc = cur.param_child
        pc.param_name = pname
        cur = pc
      else
        if !cur.static_children.has_key?(seg)
          cur.static_children[seg] = RadixNode.new(seg)
        end
        cur = cur.static_children[seg]
      end
      i += 1
    end
    cur.handlers[http_method.upcase] = RouteEntry.new(handler)
  end

  # Looks up a route for `http_method` and `path`, extracting `:param` and `*wildcard` values
  # @param http_method [String]
  # @param path [String]
  # @return [Ruby::RackApp::RouteMatch]
  def lookup(http_method, path)
    segs = RadixRouter.split_segments(path)
    # @type [Hash<String, String>]
    params = {}
    node = match_node(@root, segs, 0, params)
    return RouteMatch.new(nil, params, false) if node == nil

    verb = http_method.upcase
    if node.handlers.has_key?(verb)
      return RouteMatch.new(node.handlers[verb], params, true)
    end
    if verb == "HEAD" && node.handlers.has_key?("GET")
      return RouteMatch.new(node.handlers["GET"], params, true)
    end
    return RouteMatch.new(nil, params, node.handlers.size > 0)
  end

  # Recursive backtracking matcher (static -> :param -> *wildcard)
  # @param node [Ruby::RackApp::RadixNode]
  # @param segs [Array<String>]
  # @param idx [Integer]
  # @param params [Hash<String, String>]
  # @return [Ruby::RackApp::RadixNode?]
  def match_node(node, segs, idx, params)
    return node if idx >= segs.length

    seg = segs[idx]

    # 1. Static segment match
    if node.static_children.has_key?(seg)
      found = match_node(node.static_children[seg], segs, idx + 1, params)
      return found if found != nil
    end

    # 2. Named parameter `:param` match
    if node.param_child != nil
      # @type [Ruby::RackApp::RadixNode]
      pc = node.param_child
      had_prev = params.has_key?(pc.param_name)
      prev_val = had_prev ? params[pc.param_name] : ""
      params[pc.param_name] = seg
      found = match_node(pc, segs, idx + 1, params)
      return found if found != nil
      if had_prev
        params[pc.param_name] = prev_val
      else
        params.unset(pc.param_name)
      end
    end

    # 3. Wildcard `*splat` tail match
    if node.wildcard_child != nil
      # @type [Ruby::RackApp::RadixNode]
      wc = node.wildcard_child
      # @type [Array<String>]
      tail = []
      j = idx
      while j < segs.length
        tail << segs[j]
        j += 1
      end
      params[wc.wildcard_name] = tail.join("/")
      return wc
    end

    return nil
  end
end

# Sinatra / rack-app style web microframework implementing Ruby::Rack::Application
# @namespace Ruby::RackApp
class App
  include Ruby::Rack::Application

  # @return [Array<WsRoute>]
  attr_accessor :ws_routes
  # @return [Ruby::RackApp::RadixRouter]
  attr_accessor :router
  # @return [Array<String>]
  attr_accessor :prefix_stack
  # @return [Hash<String, String>]
  attr_accessor :default_headers
  # @return [Array<HookEntry>]
  attr_accessor :before_hooks
  # @return [Hash<String, Ruby::Rack::Application>]
  attr_accessor :mounts
  # @return [Hash<String, RouteEntry>]
  attr_accessor :error_handlers

  def initialize
    @router = RadixRouter.new
    # @type [Array<String>]
    ps = []
    @prefix_stack = ps
    # @type [Hash<String, String>]
    dh = {}
    dh["Content-Type"] = "text/plain; charset=utf-8"
    @default_headers = dh
    # @type [Array<HookEntry>]
    bh = []
    @before_hooks = bh
    # @type [Hash<String, Ruby::Rack::Application>]
    ms = {}
    @mounts = ms
    # @type [Hash<String, RouteEntry>]
    eh = {}
    @error_handlers = eh
    # @type [Array<WsRoute>]
    wr = []
    @ws_routes = wr
  end

  # Registers a WebSocket endpoint at `path` (honoring active `namespace` prefixes)
  # @param path [String]
  # @param &block [Ruby::RackApp::WsHandler]
  # @return [void]
  def ws(path, &block)
    @ws_routes << WsRoute.new(full_path(path), block) if block != nil
  end


  # Resolves a route path against any active `namespace(...)` prefixes
  # @param path [String]
  # @return [String]
  def full_path(path)
    return path if @prefix_stack.length == 0
    prefix = @prefix_stack.join("")
    return prefix if path == "" || path == "/"
    clean = path.start_with?("/") ? path : "/#{path}"
    return "#{prefix}#{clean}"
  end

  # Scopes all routes defined inside the block under `prefix` (e.g. `namespace("/api/v1") { ... }`)
  # @param prefix [String]
  # @return [void]
  def namespace(prefix, &block)
    clean = prefix.end_with?("/") && prefix.length > 1 ? prefix[0, prefix.length - 1] : prefix
    clean = "/#{clean}" if !clean.start_with?("/") && clean.length > 0
    @prefix_stack << clean
    yield
    @prefix_stack.remove_at(CInt >> (@prefix_stack.length - 1)) if @prefix_stack.length > 0
  end

  # Merges default response headers applied to every request
  # @param hdrs [Hash<String, String>]
  # @return [void]
  def headers(hdrs)
    hdrs.each do |k, v|
      @default_headers[k] = v
    end
  end

  # Registers a `before` filter executed prior to matching route handlers
  # @param &block [Ruby::RackApp::BeforeHook]
  # @return [void]
  def before(&block)
    @before_hooks << HookEntry.new(block) if block != nil
  end

  # Registers a custom error handler for an HTTP status code (e.g. 404, 405, 500)
  # @param code [Integer]
  # @param &block [Ruby::RackApp::RouteHandler]
  # @return [void]
  def error(code, &block)
    @error_handlers[code.to_s] = RouteEntry.new(block) if block != nil
  end

  # Mounts a child Rack::Application at `prefix`, stripping `prefix` from `PATH_INFO`
  # @param prefix [String]
  # @param sub_app [Ruby::Rack::Application]
  # @return [void]
  def mount(prefix, sub_app)
    clean = prefix.end_with?("/") && prefix.length > 1 ? prefix[0, prefix.length - 1] : prefix
    clean = "/#{clean}" if !clean.start_with?("/")
    @mounts[clean] = sub_app
  end

  # Registers a route for an arbitrary HTTP verb
  # @param verb [String]
  # @param path [String]
  # @param &block [Ruby::RackApp::RouteHandler]
  # @return [void]
  def route(verb, path, &block)
    @router.insert(verb, full_path(path), block) if block != nil
  end

  # @param path [String]
  # @param &block [Ruby::RackApp::RouteHandler]
  # @return [void]
  def get(path, &block)
    @router.insert("GET", full_path(path), block) if block != nil
  end

  # @param path [String]
  # @param &block [Ruby::RackApp::RouteHandler]
  # @return [void]
  def post(path, &block)
    @router.insert("POST", full_path(path), block) if block != nil
  end

  # @param path [String]
  # @param &block [Ruby::RackApp::RouteHandler]
  # @return [void]
  def put(path, &block)
    @router.insert("PUT", full_path(path), block) if block != nil
  end

  # @param path [String]
  # @param &block [Ruby::RackApp::RouteHandler]
  # @return [void]
  def patch(path, &block)
    @router.insert("PATCH", full_path(path), block) if block != nil
  end

  # @param path [String]
  # @param &block [Ruby::RackApp::RouteHandler]
  # @return [void]
  def delete(path, &block)
    @router.insert("DELETE", full_path(path), block) if block != nil
  end

  # @param path [String]
  # @param &block [Ruby::RackApp::RouteHandler]
  # @return [void]
  def options(path, &block)
    @router.insert("OPTIONS", full_path(path), block) if block != nil
  end

  # @param path [String]
  # @param &block [Ruby::RackApp::RouteHandler]
  # @return [void]
  def head(path, &block)
    @router.insert("HEAD", full_path(path), block) if block != nil
  end

  # Parses URL query string (`a=1&b=two`) into `params`
  # @param query [String]
  # @param params [Hash<String, String>]
  # @return [void]
  def parse_query_into(query, params)
    return if query.length == 0
    pairs = query.split("&")
    i = 0
    while i < pairs.length
      pair = pairs[i]
      if pair.length > 0
        eq = pair.index("=")
        if eq != nil && eq > 0
          k = pair[0, eq]
          v = pair[eq + 1, pair.length - eq - 1]
          params[k] = v if !params.has_key?(k)
        elsif !params.has_key?(pair)
          params[pair] = ""
        end
      end
      i += 1
    end
  end

  # Coerces a handler return value (String, Response, or [status, headers, body] tuple) into a Response
  # @param result [Dynamic]
  # @param ctx [Ruby::RackApp::Context]
  # @return [Ruby::Rack::Response]
  def finalize_result(result, ctx)
    return ctx.response if result == nil || result.nil?
    if result.is_a?(String)
      s = result.to_s
      ctx.response.write(s) if s.length > 0
      return ctx.response
    end
    return Ruby::Rack::Response.coerce(result)
  end


  # Dispatches a Rack `env` hash through mounts, `before` hooks, radix-tree routes, and error handlers
  # @param env [Hash<String, String>]
  # @return [Dynamic]
  def call(env)
    return call_request(Ruby::Rack::Request.from_env(env))
  end


  # Zero-copy dispatch accepting a lazy `Ruby::Rack::Request` directly
  # @param req [Ruby::Rack::Request]
  # @return [Dynamic]
  def call_request(req)
    path = req.path_info
    verb = req.request_method

    # 1. Check mounted sub-applications first (longest prefix match)
    # @type [String?]
    matched_mount = nil
    @mounts.each do |prefix, _sub|
      if path == prefix || path.start_with?("#{prefix}/")
        if matched_mount == nil || prefix.length > matched_mount.length
          matched_mount = prefix
        end
      end
    end

    if matched_mount != nil
      # @type [String]
      mp = matched_mount
      sub_app = @mounts[mp]
      base_env = req.env
      # @type [Hash<String, String>]
      sub_env = {}
      base_env.each do |k, v|
        sub_env[k] = v
      end
      orig_script = base_env.has_key?("SCRIPT_NAME") ? base_env["SCRIPT_NAME"] : ""
      sub_env["SCRIPT_NAME"] = "#{orig_script}#{mp}"
      rem = path[mp.length, path.length - mp.length]
      sub_env["PATH_INFO"] = rem.length > 0 ? rem : "/"
      # @type [Ruby::Rack::Response]
      sub_res = Ruby::Rack::Response.coerce(sub_app.call(sub_env))

      @default_headers.each do |hk, hv|
        if !sub_res.headers.has_key?(hk)
          sub_res.set_header(hk, hv)
        end
      end
      return sub_res
    end

    # 2. Build fresh Response with default headers and Request Context
    res = Ruby::Rack::Response.with_headers("", 200, @default_headers)
    match = @router.lookup(verb, path)
    parse_query_into(req.query_string, match.params)
    ctx = Context.new(req, res, match.params)

    # 3. Run `before` hooks
    hi = 0
    while hi < @before_hooks.length
      @before_hooks[hi].invoke(ctx)
      hi += 1
    end

    # 4. Invoke matched route handler or 404 / 405 error handler
    if match.entry != nil
      # @type [Ruby::RackApp::RouteEntry]
      entry = match.entry
      raw = entry.invoke(ctx)
      return finalize_result(raw, ctx)
    end

    err_code = match.path_matched ? 405 : 404
    ctx.response.status = err_code
    err_key = err_code.to_s
    if @error_handlers.has_key?(err_key)
      err_entry = @error_handlers[err_key]
      return finalize_result(err_entry.invoke(ctx), ctx)
    end

    return ctx.text(err_code == 405 ? "Method Not Allowed" : "Not Found", err_code)
  end

end
