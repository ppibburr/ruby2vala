package "gio-2.0"
package "posix"

# @namespace Ruby
class BasicSocket < RubyFullObject
  # @return [GLib::IOStream]
  attr_accessor :stream
  # @return [GLib::DataInputStream]
  attr_accessor :dis
  # @return [GLib::OutputStream]
  attr_accessor :os

  # @param stream [GLib::IOStream]
  def initialize(stream)
    @stream = stream
    @dis = GLib::DataInputStream.new(stream.input_stream)
    @os = stream.output_stream
  end

  # @param data [String]
  # @return [Integer]
  def write(data)
    written = 0
    <<~VALA
      size_t _bw = 0; this._os.write_all (data.data, out _bw); written = (int64) _bw;
    VALA
    return written
  end

  # @param line [String]
  # @return [void]
  def puts(line = "")
    if line.end_with?("\n")
      write(line)
    else
      write("#{line}\n")
    end
  end

  # @return [void]
  def flush
    @os.flush
  end

  # @return [String?]
  def gets
    # @type [String?]
    line = nil
    <<~VALA
      size_t _len = 0; line = this._dis.read_line_utf8 (out _len);
    VALA
    return line != nil ? "#{line}\n" : nil
  end

  # @async
  # @throws [GLib.Error]
  # @return [String?]
  def gets_async
    raise RubyError::IO, "" if false
    
    # @type [String?]
    line = nil
    <<~VALA
      size_t _len = 0; line = yield this._dis.read_line_utf8_async (GLib.Priority.DEFAULT, null, out _len);
    VALA
    return line != nil ? "#{line}\n" : nil
  end

  # @param max_bytes [Integer]
  # @return [String]
  def read(max_bytes = 4096)
    res = ""
    <<~VALA
      uint8[] _buf = new uint8[(size_t) max_bytes]; ssize_t _n = this._dis.read (_buf); if (_n > 0) { res = (string) _buf[0:_n]; }
    VALA
    return res
  end

  # @return [Boolean]
  def closed?
    return @stream.is_closed
  end

  # @return [void]
  def close
    @stream.close unless @stream.is_closed
  end
end

# @namespace Ruby
class TCPSocket < BasicSocket
  # @param host [String]
  # @param port [Integer]
  def initialize(host, port)
    client = GLib::SocketClient.new
    # @type [GLib::IOStream]
    conn = nil
    <<~VALA
      conn = client.connect_to_host (host, (uint16) port);
    VALA
    super(conn)
  end

  # @param stream [GLib::IOStream]
  # @return [TCPSocket]
  def self.from_stream(stream)
    sock = Ruby::TCPSocket.as?(GLib::Object.new(typeof(Ruby::TCPSocket)))
    raise RubyError::IO, "Failed to allocate TCPSocket" if sock == nil

    sock.stream = stream
    sock.dis = GLib::DataInputStream.new(stream.input_stream)
    sock.os = stream.output_stream
    return sock
  end


  # @param host [String]
  # @param port [Integer]
  # @return [TCPSocket]
  def self.open(host, port)
    return TCPSocket.new(host, port)
  end
end

# @namespace Ruby
class TCPServer < RubyFullObject
  # @return [GLib::SocketListener]
  attr_accessor :listener
  # @return [Integer]
  attr_accessor :port

  # @param port [Integer]
  # @param host [String]
  def initialize(port, host = "127.0.0.1")
    @listener = GLib::SocketListener.new
    bound_port = port
    <<~VALA
      var _inet = new GLib.InetAddress.from_string (host); var _saddr = new GLib.InetSocketAddress (_inet, (uint16) port); GLib.SocketAddress _eff; this._listener.add_address (_saddr, GLib.SocketType.STREAM, GLib.SocketProtocol.TCP, null, out _eff); if (_eff is GLib.InetSocketAddress) { bound_port = (int64) ((GLib.InetSocketAddress) _eff).get_port (); }
    VALA
    @port = bound_port
  end

  # @return [Integer]
  def local_port
    return @port
  end

  # @return [TCPSocket]
  def accept
    # @type [GLib::IOStream]
    conn = nil
    <<~VALA
      conn = this._listener.accept (null);
    VALA
    return TCPSocket.from_stream(conn)
  end

  # @async
  # @return [TCPSocket]
  def accept_async
    # @type [GLib::IOStream]
    conn = nil
    <<~VALA
      conn = yield this._listener.accept_async (null);
    VALA
    return TCPSocket.from_stream(conn)
  end

  # @return [void]
  def close
    @listener.close
  end
end

# @namespace Ruby
class UNIXSocket < BasicSocket
  # @param stream [GLib::IOStream]
  def initialize(stream)
    super(stream)
  end

  # @return [Array<UNIXSocket>]
  def self.pair
    # @type [Array<UNIXSocket>]
    pair_list = []
    <<~VALA
      int[] _sv = new int[2]; if (Posix.socketpair (Posix.AF_UNIX, Posix.SOCK_STREAM, 0, _sv) != 0) { throw new RubyRuntime.RubyError.IO ("socketpair failed"); } var _s0 = new GLib.Socket.from_fd (_sv[0]); var _s1 = new GLib.Socket.from_fd (_sv[1]); pair_list.add (new Ruby.UNIXSocket (GLib.SocketConnection.factory_create_connection (_s0))); pair_list.add (new Ruby.UNIXSocket (GLib.SocketConnection.factory_create_connection (_s1)));
    VALA
    return pair_list
  end
end
