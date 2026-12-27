require "socket"

require "socket"

# @namespace Ruby
class AServer < RubyFullObject
  # @return [Integer]
  attr_accessor :port
  # @return [String]
  attr_accessor :host
  # @return [Integer]
  attr_accessor :max_connections
  # @return [Boolean]
  attr_accessor :audit
  # @return [Boolean]
  attr_accessor :debug
  # @return [Ruby::TCPServer?]
  attr_accessor :tcp_server
  # @return [GLib.MainLoop?]
  attr_accessor :main_loop
  # @return [Integer]
  attr_accessor :active_connections
  # @return [Boolean]
  attr_accessor :running

  # @param port [Integer]
  # @param host [String]
  # @param max_connections [Integer]
  # @param audit [Boolean]
  # @param debug [Boolean]
  def initialize(port, host = "127.0.0.1", max_connections = 1024, audit = false, debug = false)
    @port = port
    @host = host
    @max_connections = max_connections
    @audit = audit
    @debug = debug
    @tcp_server = nil
    @main_loop = nil
    @active_connections = 0
    @running = false
  end


  # Override in subclasses to handle each client connection asynchronously.
  # @async
  # @throws [GLib.Error]
  # @param io [TCPSocket]
  # @return [void]
  def serve(io)
    raise RubyError::IO, "" if false
    # default no-op; subclasses override with `defer io.gets_async`, `io.puts(...)`, etc.
  end

  # Lifecycle hooks (override in subclasses if needed)
  # @return [void]
  def starting
    puts "[AServer] listening on #{@host}:#{@port}" if @audit
  end

  # @return [void]
  def stopping
    puts "[AServer] stopped on #{@host}:#{@port}" if @audit
  end

  # @param client_port [Integer]
  # @return [void]
  def connecting(client_port)
    puts "[AServer] client connected (active=#{@active_connections})" if @audit
  end

  # @param client_port [Integer]
  # @return [void]
  def disconnecting(client_port)
    puts "[AServer] client disconnected (active=#{@active_connections})" if @audit
  end

  # @return [Integer]
  def connections
    return @active_connections
  end

  # @return [Boolean]
  def stopped?
    return !@running
  end

  # @async
  # @param io [TCPSocket]
  # @return [void]
  def _handle_client(io)
    @active_connections += 1
    connecting(@port)
    begin
      defer serve(io)
    rescue => e
      puts "[AServer] error: #{e}" if @debug
    ensure
      io.close unless io.closed?
      @active_connections -= 1
      disconnecting(@port)
    end
  end

  # @async
  # @return [void]
  def _accept_loop
    # @type [Ruby::TCPServer?]
    srv = @tcp_server
    return if srv == nil
    while @running
      begin
        client = defer srv.accept_async
        break if !@running
        if @active_connections >= @max_connections
          client.close
        else
          method(:_handle_client).begin(client)
        end
      rescue => e
        break if !@running
        puts "[AServer] accept error: #{e}" if @debug
      end
    end
  end

  # Stops accepting new connections and quits the server's MainLoop
  # @return [void]
  def stop
    return if !@running
    @running = false
    # @type [Ruby::TCPServer?]
    srv = @tcp_server
    if srv != nil
      srv.close
      @tcp_server = nil
    end
    stopping
    # @type [GLib.MainLoop?]
    ml = @main_loop
    if ml != nil
      ml.quit
    end
  end

  # Runs the server's GLib.MainLoop until `stop` is called
  # @return [void]
  def join
    # @type [GLib.MainLoop?]
    ml = @main_loop
    if ml != nil && @running
      ml.run
    end
  end



  # Starts accepting connections non-blockingly on the active GLib.MainLoop
  # @param loop [GLib.MainLoop?]
  # @return [void]
  def start(loop = nil)
    return if @running
    srv = TCPServer.new(@port, @host)
    @tcp_server = srv
    @port = srv.local_port
    @main_loop = loop != nil ? loop : GLib::MainLoop.new
    @running = true
    starting
    method(:_accept_loop).begin
  end

  # Alias matching Ruby's GServer#shutdown
  # @return [void]
  def shutdown
    stop
  end
end
