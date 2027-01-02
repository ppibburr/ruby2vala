# @namespace Ruby

package "gio-2.0"

# @namespace Ruby
# @pre-req RubyRuntime::BasicObject
module GenericWritable
  # @param str [String]
  # @return [Integer]
  # @throws
  def write(str); 
  end

  # @param str [String]
  # @return [Integer]
  # @throws
  def puts(str = ""); 
  end

  # @throws
  # @return [void]
  def flush;
  end

  # @throws
  # @return [void]
  def close; 
  end

  # @return [Boolean]
  def closed?;
  end
end

class IO < RubyFullObject
  include GenericWritable
  
  SEEK_SET = 0
  SEEK_CUR = 1
  SEEK_END = 2

  attr_accessor :lineno
  attr_accessor :sync
  
  # @return [CInt64]
  attr_reader :pid

  # @param in_stream [GLib.InputStream?]
  # @param out_stream [GLib.OutputStream?]
  # @param io_stream [GLib.IOStream?]
  def initialize(in_stream = nil, out_stream = nil, io_stream = nil)
    @io_stream = io_stream
    @in_stream = in_stream
    @out_stream = out_stream

    # @type [GLib::Subprocess?]
    @subproc = nil
    @pid = 0

    if @io_stream != nil
      @in_stream = @io_stream.get_input_stream if @in_stream == nil
      @out_stream = @io_stream.get_output_stream if @out_stream == nil
    end

    @din = @in_stream != nil ? GLib::DataInputStream.new(@in_stream) : nil
    @dout = @out_stream != nil ? GLib::DataOutputStream.new(@out_stream) : nil
    @closed = false
    @eof = false
    @lineno = 0
    @sync = false
  end

  # @return [Boolean]
  def closed?
    return @closed
  end

  # @return [Boolean]
  def eof?
    return @eof
  end

  # @return [Boolean]
  def eof
    return @eof
  end

  # @return [void]
  def close
    return if @closed
    @closed = true
    @din.close if @din != nil
    @dout.close if @dout != nil
    @io_stream.close if @io_stream != nil
    if @subproc != nil
      @subproc.wait
      RubyRuntime.last_status = Int64 >> @subproc.get_exit_status
    end
  end


  # @return [void]
  def flush
    return if @closed
    @dout.flush if @dout != nil
    @out_stream.flush if @out_stream != nil
  end
  
  # @return [GLib.Seekable?]
  def get_seekable
    if @io_stream != nil
      return GLib::Seekable.as?(@io_stream)
    end
    if @in_stream != nil
      return GLib::Seekable.as?(@in_stream)
    end
    if @out_stream != nil
      return GLib::Seekable.as?(@out_stream)
    end
    return nil
  end
  

  # @return [Integer]
  def pos
    if @din != nil
      seeker = GLib::Seekable.as?(@din)
      return seeker.tell if seeker != nil
    end
    if @io_stream != nil
      seeker = GLib::Seekable.as?(@io_stream)
      return seeker.tell if seeker != nil
    end
    if @in_stream != nil
      seeker = GLib::Seekable.as?(@in_stream)
      return seeker.tell if seeker != nil
    end
    if @out_stream != nil
      seeker = GLib::Seekable.as?(@out_stream)
      return seeker.tell if seeker != nil
    end
    return 0
  end


  # @return [Integer]
  def tell
    return pos
  end

  # @param offset [Integer]
  # @param whence [Integer]
  # @return [Integer]
  def seek(offset, whence = 0)
    stype = GLib::SeekType::SET
    if whence == 1
      stype = GLib::SeekType::CUR
    elsif whence == 2
      stype = GLib::SeekType::END
    end

    if @din != nil
      seeker = GLib::Seekable.as?(@din)
      if seeker != nil && seeker.can_seek
        seeker.seek(offset, stype)
        @eof = false
        return 0
      end
    end

    if @io_stream != nil
      seeker = GLib::Seekable >> @io_stream
      if seeker != nil && seeker.can_seek
        seeker.seek(offset, stype)
        @eof = false
        return 0
      end
    end

    if @in_stream != nil
      seeker = GLib::Seekable >> @in_stream
      if seeker != nil && seeker.can_seek
        seeker.seek(offset, stype)
        @eof = false
        return 0
      end
    end

    if @out_stream != nil
      seeker = GLib::Seekable >> @out_stream
      if seeker != nil && seeker.can_seek
        seeker.seek(offset, stype)
        return 0
      end
    end

    return -1
  end

  # @return [Integer]
  def rewind
    @lineno = 0
    @eof = false
    return seek(0, 0)
  end

  # @param str [String]
  # @return [Integer]
  def write(str)
    return 0 if @closed || @dout == nil
    @dout.put_string(str)
    @dout.flush if @sync
    return str.length
  end

  # @param str [String]
  # @return [Integer]
  def print(str = "")
    return write(str)
  end

  # @param str [String]
  # @return [Integer]
  def puts(str = "")
    if str.end_with?("\n")
      return write(str)
    end
    return write("#{str}\n")
  end

  # @return [String?]
  def gets
    return nil if @closed || @din == nil
    # @type [SizeT]
    len = 0
    line = @din.read_line(len)
    if line == nil
      @eof = true
      return nil
    end
    @lineno += 1
    return "#{line}\n"
  end

  # @return [String]
  def readline
    line = gets
    if line == nil
      raise "EOFError: end of file reached"
    end
    return line
  end

  # FIXME: we should'nt have to be explicit with lines type... (didn't before)
  # @return [Array<String>]
  def readlines
    # FIXME: we should'nt have to be explicit with lines type... (didn't before)
    # @type [Array<String>]
    lines = []
    while true
      line = gets
      break if line == nil
      lines << line
    end
    return lines
  end

  # @param length [Integer]
  # @return [String]
  def read(length = -1)
    return "" if @closed || @din == nil
    if length < 0
      # @type [SizeT]
      len = 0
      data = @din.read_upto("\0", 0, len)
      @eof = true
      return data == nil ? "" : data
    end
    bytes = @din.read_bytes(SizeT >> length)
    if bytes.get_size == 0
      @eof = true
      return ""
    end
    return String >> bytes.get_data
  end

  # @return [Integer]
  def getbyte
    return -1 if @closed || @din == nil
    b = @din.read_byte
    return Int >> b
  end

  # @return [String?]
  def getc
    b = getbyte
    return nil if b < 0
    return "#{b.chr}"
  end
  
  # @param sub [GLib.Subprocess]
  # @return [void]
  def attach_subprocess(sub)
    @subproc = sub
    id_str = sub.get_identifier
    @pid = id_str != nil ? id_str.to_i : 0
  end
  
  
  # @param cmd [String]
  # @param mode [String]
  # @return [Ruby::IO]
  def self.popen(cmd, mode = "r")
    flags = GLib::SubprocessFlags::NONE
    if mode.include?("w") || mode.include?("+")
      flags = GLib::SubprocessFlags::STDIN_PIPE | GLib::SubprocessFlags::STDOUT_PIPE
    else
      flags = GLib::SubprocessFlags::STDOUT_PIPE
    end
    #argv = ["/bin/sh", "-c", cmd]
    sub = GLib::Subprocess.new(flags, "/bin/sh", "-c", cmd)
    io = IO.new(sub.get_stdout_pipe, sub.get_stdin_pipe)
    io.attach_subprocess(sub)
    if block_given?
      begin
        yield(io)
      ensure
        io.close
      end
    end
    return io
  end
end
