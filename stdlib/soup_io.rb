# @namespace Ruby
package "libsoup-3.0"
require "io"

# @delegate SocketTextHandler
# @param message [String]
# @return [void]
def socket_text_handler(message); end

# @delegate SocketCloseHandler
# @return [void]
def socket_close_handler; end

# Zero-copy IO + GLib.InputStream / GLib.OutputStream wrapper for libsoup-3.0:
# - Server side (`Soup.ServerMessage`): `request_body` -> input, `response_body` -> output
# - Client side (`Soup.Message`):       `MemoryOutputStream` -> `set_request_body_from_bytes` on `flush`,
#                                       plus `feed_bytes` for reading responses
class SoupMessageIO < RubyFullObject
  include Ruby::GenericWritable

  SEEK_SET = 0
  SEEK_CUR = 1
  SEEK_END = 2

  <<~VALA
    private Soup.MessageBody? _in_body = null;
    private Soup.MessageBody? _out_body = null;
    private Soup.Message? _client_msg = null;
    private GLib.Bytes? _in_bytes = null;
    private bool _in_loaded = false;
    private int64 _in_pos = 0;

    private GLib.MemoryOutputStream? _out_stream = null;
    private int64 _out_pos = 0;
    private bool _out_dirty = false;
    private bool _out_flushed = false;
    private bool _closed = false;
  VALA

  # @param in_body [Soup::MessageBody?]
  # @param out_body [Soup::MessageBody?]
  # @param initial_pos [Integer] (0 = start, >0 = byte offset, -1 = end of existing content)
  def initialize(in_body, out_body, initial_pos = 0)
    <<~VALA
      this._in_body = in_body;
      this._out_body = out_body;
      if (initial_pos < 0) {
        this.ensure_input ();
        this.ensure_output ();
        this._in_pos = this._in_bytes != null ? (int64) this._in_bytes.get_size () : 0;
        this._out_pos = this._out_stream != null ? (int64) this._out_stream.get_data_size () : 0;
        if (this._out_stream != null) {
          try { this._out_stream.seek (this._out_pos, GLib.SeekType.SET); } catch (GLib.Error _e) {}
        }
      } else {
        this._in_pos = initial_pos;
        this._out_pos = initial_pos;
      }
    VALA
  end

  # @param msg [Soup::ServerMessage]
  # @param initial_pos [Integer]
  # @return [SoupMessageIO]
  def self.for_server(msg, initial_pos = 0)
    # @type [Soup::MessageBody?]
    ib = nil
    # @type [Soup::MessageBody?]
    ob = nil
    <<~VALA
      ib = msg.get_request_body ();
      ob = msg.get_response_body ();
    VALA
    return SoupMessageIO.new(ib, ob, initial_pos)
  end

  # @param msg [Soup::Message]
  # @param initial_pos [Integer]
  # @return [SoupMessageIO]
  def self.for_client(msg, initial_pos = 0)
    io = SoupMessageIO.new(nil, nil, initial_pos)
    <<~VALA
      io._client_msg = msg;
    VALA
    return io
  end

  # @param bytes [GLib.Bytes]
  # @return [SoupMessageIO]
  def feed_bytes(bytes)
    <<~VALA
      this._in_bytes = bytes;
      this._in_loaded = true;
      this._in_pos = 0;
    VALA
    return self
  end

  # @return [void]
  def ensure_input
    <<~VALA
      if (!this._in_loaded) {
        this._in_loaded = true;
        if (this._in_body != null && this._in_body.length > 0) {
          this._in_bytes = this._in_body.flatten ();
        }
      }
    VALA
  end

  # @return [void]
  def ensure_output
    <<~VALA
      if (this._out_stream == null) {
        this._out_stream = new GLib.MemoryOutputStream.resizable ();
        if (this._out_body != null && this._out_body.length > 0) {
          var flat = this._out_body.flatten ();
          if (flat != null && flat.get_data () != null && flat.get_size () > 0) {
            try {
              this._out_stream.write_bytes (flat);
            } catch (GLib.Error _e) {}
          }
          this._out_body.truncate ();
        }
        try {
          this._out_stream.seek (this._out_pos, GLib.SeekType.SET);
        } catch (GLib.Error _e) {}
      }
    VALA
  end

  # @return [GLib.InputStream]
  def input_stream
    ensure_input
    # @type [GLib.InputStream]
    st = nil
    <<~VALA
      var bytes = this._in_bytes ?? new GLib.Bytes ({});
      var mis = new GLib.MemoryInputStream.from_bytes (bytes);
      try {
        mis.seek (this._in_pos, GLib.SeekType.SET);
      } catch (GLib.Error _e) {}
      st = mis;
    VALA
    return st
  end

  # @return [GLib.OutputStream]
  def output_stream
    ensure_output
    # @type [GLib.OutputStream]
    st = nil
    <<~VALA
      this._out_dirty = true;
      st = this._out_stream;
    VALA
    return st
  end

  # @return [Integer]
  def size
    ensure_input
    res = 0
    <<~VALA
      if (this._in_bytes != null) {
        res = (int64) this._in_bytes.get_size ();
      }
    VALA
    return res
  end

  # @return [Integer]
  def pos
    res = 0
    <<~VALA
      res = this._in_pos;
    VALA
    return res
  end

  # @param new_pos [Integer]
  # @return [Integer]
  def pos=(new_pos)
    <<~VALA
      int64 p = new_pos < 0 ? 0 : new_pos;
      this._in_pos = p;
      this._out_pos = p;
      if (this._out_stream != null) {
        try {
          this._out_stream.seek (p, GLib.SeekType.SET);
        } catch (GLib.Error _e) {}
      }
    VALA
    return new_pos
  end

  # @return [void]
  def rewind
    set_pos(0)
  end

  # @param offset [Integer]
  # @param whence [Integer]
  # @return [Integer]
  def seek(offset, whence = 0)
    total = size
    cur = pos
    target = offset
    if whence == 1
      target = cur + offset
    elsif whence == 2
      target = total + offset
    end
    target = 0 if target < 0
    set_pos(target)
    return 0
  end

  # @return [Boolean]
  def eof?
    return pos >= size
  end

  # @param len [Integer?]
  # @return [String?]
  def read(len = nil)
    ensure_input
    # @type [String?]
    out_str = nil
    <<~VALA
      if (this._in_bytes == null) {
        if (len == null) out_str = "";
      } else {
        size_t total = this._in_bytes.get_size ();
        if ((size_t) this._in_pos >= total) {
          if (len == null) out_str = "";
        } else {
          size_t avail = total - (size_t) this._in_pos;
          size_t take = (len == null || (size_t) len > avail) ? avail : (size_t) len;
          unowned uint8[] raw = this._in_bytes.get_data ();
          out_str = ((string) (&raw[this._in_pos])).substring (0, (long) take);
          this._in_pos += (int64) take;
        }
      }
    VALA
    return out_str
  end

  # @param sep [String]
  # @return [String?]
  def gets(sep = "\n")
    ensure_input
    # @type [String?]
    line = nil
    <<~VALA
      if (this._in_bytes != null) {
        size_t total = this._in_bytes.get_size ();
        if ((size_t) this._in_pos < total) {
          unowned uint8[] raw = this._in_bytes.get_data ();
          size_t start = (size_t) this._in_pos;
          size_t end = total;
          if (sep.length == 1) {
            uint8 target = (uint8) sep[0];
            for (size_t i = start; i < total; i++) {
              if (raw[i] == target) {
                end = i + 1;
                break;
              }
            }
          } else if (sep.length > 1) {
            var tail = ((string) (&raw[start])).substring (0, (long) (total - start));
            int idx = tail.index_of (sep);
            if (idx >= 0) end = start + (size_t) idx + (size_t) sep.length;
          }
          size_t n = end - start;
          line = ((string) (&raw[start])).substring (0, (long) n);
          this._in_pos = (int64) end;
        }
      }
    VALA
    return line
  end

  # @param str [String]
  # @return [Integer]
  # @throws
  def write(str)
    n = str.length
    return 0 if n == 0
    ensure_output
    <<~VALA
      this._out_stream.seek (this._out_pos, GLib.SeekType.SET);
      size_t written = 0;
      this._out_stream.write_all (str.data, out written);
      this._out_pos += (int64) written;
      this._out_dirty = true;
    VALA
    return n
  end

  # @param str [String]
  # @return [SoupMessageIO]
  # @throws
  def <<(str)
    write(str)
    return self
  end

  # @param str [String]
  # @return [Integer]
  # @throws
  def puts(str = "")
    if str.end_with?("\n")
      return write(str)
    end
    return write("#{str}\n")
  end

  # @param content_type [String]
  # @return [void]
  # @throws
  def flush_with_type(content_type)
    <<~VALA
      if (this._out_dirty && !this._out_flushed && this._out_stream != null) {
        this._out_flushed = true;
        this._out_stream.close ();
        var taken_bytes = this._out_stream.steal_as_bytes ();
        if (taken_bytes != null && taken_bytes.get_size () > 0) {
          if (this._out_body != null) {
            this._out_body.append_bytes (taken_bytes);
          } else if (this._client_msg != null) {
            this._client_msg.set_request_body_from_bytes (content_type, taken_bytes);
          }
        }
      }
    VALA
  end

  # @return [void]
  # @throws
  def flush
    flush_with_type("text/plain; charset=utf-8")
  end

  # @return [void]
  # @throws
  def close
    flush
    <<~VALA
      this._closed = true;
    VALA
  end

  # @return [Boolean]
  def closed?
    res = false
    <<~VALA
      res = this._closed;
    VALA
    return res
  end
end

# Bidirectional request/response socket pair over `Soup.ServerMessage`
class SoupMessageSocket < RubyFullObject
  include Ruby::GenericWritable

  # @return [SoupMessageIO]
  attr_accessor :input
  # @return [SoupMessageIO]
  attr_accessor :output

  <<~VALA
    private Soup.ServerMessage _msg;
  VALA

  # @param msg [Soup::ServerMessage]
  # @param initial_in_pos [Integer]
  # @param initial_out_pos [Integer]
  def initialize(msg, initial_in_pos = 0, initial_out_pos = 0)
    # @type [Soup::MessageBody?]
    req_b = nil
    # @type [Soup::MessageBody?]
    res_b = nil
    <<~VALA
      this._msg = msg;
      req_b = msg.get_request_body ();
      res_b = msg.get_response_body ();
    VALA
    @input = SoupMessageIO.new(req_b, nil, initial_in_pos)
    @output = SoupMessageIO.new(nil, res_b, initial_out_pos)
  end

  # @return [GLib.OutputStream]
  def output_stream
    return @output.output_stream
  end

  # @param len [Integer?]
  # @return [String?]
  def read(len = nil)
    return @input.read(len)
  end

  # @param sep [String]
  # @return [String?]
  def gets(sep = "\n")
    return @input.gets(sep)
  end

  # @return [Boolean]
  def eof?
    return @input.eof?
  end

  # @return [void]
  def rewind
    @input.rewind
    @output.rewind
  end

  # @param str [String]
  # @return [Integer]
  # @throws
  def write(str)
    return @output.write(str)
  end

  # @param str [String]
  # @return [Integer]
  # @throws
  def puts(str = "")
    return @output.puts(str)
  end

  # @param content_type [String]
  # @return [void]
  # @throws
  def flush_with_type(content_type)
    @output.flush_with_type(content_type)
    <<~VALA
      if (this._msg != null) {
        this._msg.get_response_headers ().replace ("Content-Type", content_type);
      }
    VALA
  end

  # @return [void]
  # @throws
  def flush
    flush_with_type("text/plain; charset=utf-8")
  end

  # @return [void]
  # @throws
  def close
    flush
    @input.close
    @output.close
  end

  # @return [Boolean]
  def closed?
    return @output.closed?
  end
end

# WebSocket message-framed socket over `Soup.WebsocketConnection` implementing `Ruby::GenericWritable`
class SoupWebsocketSocket < RubyFullObject
  include Ruby::GenericWritable

  <<~VALA
    private Soup.WebsocketConnection _conn;
  VALA

  # @param conn [Soup::WebsocketConnection]
  def initialize(conn)
    <<~VALA
      this._conn = conn;
    VALA
  end

  # @param str [String]
  # @return [Integer]
  # @throws
  def write(str)
    return 0 if str.length == 0
    <<~VALA
      if (this._conn != null && this._conn.get_state () == Soup.WebsocketState.OPEN) {
        this._conn.send_text (str);
      }
    VALA
    return str.length
  end

  # @param str [String]
  # @return [Integer]
  # @throws
  def puts(str = "")
    if str.end_with?("\n")
      return write(str)
    end
    return write("#{str}\n")
  end

  # @param data [GLib.Bytes]
  # @return [void]
  def send_binary(data)
    <<~VALA
      if (this._conn != null && this._conn.get_state () == Soup.WebsocketState.OPEN) {
        this._conn.send_binary (data.get_data ());
      }
    VALA
  end

  # @param &block [owned SocketTextHandler]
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

  # @param &block [owned SocketCloseHandler]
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

  # @return [void]
  # @throws
  def flush
  end

  # @return [void]
  # @throws
  def close
    <<~VALA
      if (this._conn != null && this._conn.get_state () == Soup.WebsocketState.OPEN) {
        this._conn.close (Soup.WebsocketCloseCode.NORMAL, null);
      }
    VALA
  end

  # @return [Boolean]
  def closed?
    res = true
    <<~VALA
      res = (this._conn == null || this._conn.get_state () != Soup.WebsocketState.OPEN);
    VALA
    return res
  end
end


