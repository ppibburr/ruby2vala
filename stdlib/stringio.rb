require "io"

# @namespace Ruby
class StringIO < RubyFullObject
  include Ruby::GenericWritable

  # @param initial [String]
  def initialize(initial = "")
    # @type [String]
    @_buf = initial
    # @type [Integer]
    @_pos = 0
    # @type [Boolean]
    @_closed_read = false
    # @type [Boolean]
    @_closed_write = false
  end

  # @param initial [String]
  # @yield [StringIO]
  # @return [StringIO]
  def self.open(initial = "", &block)
    sio = StringIO.new(initial)
    if block != nil
      begin
        block.call(sio)
      ensure
        sio.close
      end
    end
    return sio
  end

  # @return [String]
  def string
    return @_buf
  end

  # @param str [String]
  # @return [String]
  def string=(str)
    @_buf = str
    @_pos = 0
    return @_buf
  end

  # @return [Integer]
  def pos
    return @_pos
  end

  # @param new_pos [Integer]
  # @return [Integer]
  def pos=(new_pos)
    raise "Negative seek offset" if new_pos < 0
    @_pos = new_pos
    return @_pos
  end

  # @return [Integer]
  def tell
    return @_pos
  end

  # @param offset [Integer]
  # @param whence [Integer]
  # @return [Integer]
  def seek(offset, whence = 0)
    # 0 = SEEK_SET, 1 = SEEK_CUR, 2 = SEEK_END
    target = offset
    if whence == 1
      target = @_pos + offset
    elsif whence == 2
      target = @_buf.length + offset
    end
    raise "Invalid argument - negative seek offset" if target < 0
    @_pos = target
    return 0
  end

  # @return [Integer]
  def rewind
    @_pos = 0
    return 0
  end

  # @return [Boolean]
  def eof?
    check_readable
    return @_pos >= @_buf.length
  end

  # @return [Boolean]
  def eof
    return eof?
  end

  # @return [Integer]
  def length
    return @_buf.length
  end

  # @return [Integer]
  def size
    return @_buf.length
  end

  # @return [Boolean]
  def empty?
    return @_buf.length == 0
  end

  # @param str [String]
  # @return [Integer]
  def write(str)
    check_writable
    len = @_buf.length
    if @_pos > len
      pad = ""
      i = len
      while i < @_pos
        pad = pad + "\0"
        i += 1
      end
      @_buf = @_buf + pad
      len = @_buf.length
    end

    prefix = @_pos > 0 ? @_buf[0, @_pos] : ""
    after_pos = @_pos + str.length
    suffix = after_pos < len ? @_buf[after_pos, len - after_pos] : ""
    @_buf = prefix + str + suffix
    @_pos += str.length
    return str.length
  end

  # @param str [String]
  # @return [StringIO]
  def <<(str)
    write(str)
    return self
  end

  # @param str [String]
  # @return [Integer]
  def puts(str = "")
    if str.end_with?("\n")
      return write(str)
    end
    return write(str + "\n")
  end


  # @param str [String]
  def print(str = "")
    write(str)
    return
  end

  # @param ch [String]
  # @return [String]
  def putc(ch)
    c = ch.length > 0 ? ch[0, 1] : ""
    write(c)
    return c
  end

  # @param length [Integer?]
  # @return [String?]
  def read(length = nil)
    check_readable
    total = @_buf.length
    if length == nil
      return "" if @_pos >= total
      res = @_buf[@_pos, total - @_pos]
      @_pos = total
      return res
    end

    req = Int64 >> length
    return "" if req == 0
    return nil if @_pos >= total
    avail = total - @_pos
    take = req < avail ? req : avail
    res = @_buf[@_pos, take]
    @_pos += take
    return res
  end

  # @param sep [String?]
  # @return [String?]
  def gets(sep = "\n")
    check_readable
    total = @_buf.length
    return nil if @_pos >= total

    if sep == nil
      res = @_buf[@_pos, total - @_pos]
      @_pos = total
      return res
    end

    if sep.length == 0
      # Paragraph mode: read until two or more consecutive newlines
      while @_pos < total && @_buf[@_pos, 1] == "\n"
        @_pos += 1
      end
      return nil if @_pos >= total
      rem = @_buf[@_pos, total - @_pos]
      pidx = rem.index("\n\n")
      if pidx == nil
        @_pos = total
        return rem
      end
      end_off = (Int64 >> pidx) + 2
      while (@_pos + end_off) < total && @_buf[@_pos + end_off, 1] == "\n"
        end_off += 1
      end
      res = @_buf[@_pos, end_off]
      @_pos += end_off
      return res
    end

    rem = @_buf[@_pos, total - @_pos]
    idx = rem.index(sep)
    if idx == nil
      @_pos = total
      return rem
    end
    take = (Int64 >> idx) + sep.length
    res = @_buf[@_pos, take]
    @_pos += take
    return res
  end

  # @param sep [String?]
  # @return [String]
  def readline(sep = "\n")
    line = gets(sep)
    raise "end of file reached" if line == nil
    return line
  end

  # @param sep [String?]
  # @return [Array<String>]
  def readlines(sep = "\n")
    # @type [Array<String>]
    lines = []
    while true
      line = gets(sep)
      break if line == nil
      lines << line
    end
    return lines
  end

  # @param sep [String?]
  # @yield [String]
  # @return [StringIO]
  def each_line(sep = "\n", &block)
    sep ||= "\n"
  
    while true
      line = gets(sep)
      break if line == nil
      block.call(line) if block != nil
    end
    return self
  end

  # @param sep [String?]
  # @yield [String]
  # @return [StringIO]
  def each(sep = "\n", &block)
    return each_line(sep, &block)
  end

  # @return [String?]
  def getc
    check_readable
    return nil if @_pos >= @_buf.length
    ch = @_buf[@_pos, 1]
    @_pos += 1
    return ch
  end

  # @return [String]
  def readchar
    ch = getc
    raise "end of file reached" if ch == nil
    return ch
  end

  # @param ch [String]
  def ungetc(ch)
    check_readable
    return if ch.length == 0
    c = ch[0, 1]
    if @_pos > 0
      @_pos -= 1
      prefix = @_pos > 0 ? @_buf[0, @_pos] : ""
      after = @_pos + 1
      suffix = after < @_buf.length ? @_buf[after, @_buf.length - after] : ""
      @_buf = prefix + c + suffix
    else
      @_buf = c + @_buf
    end
    return
  end

  # @param len [Integer]
  # @return [Integer]
  def truncate(len)
    check_writable
    raise "Invalid argument - negative length" if len < 0
    cur = @_buf.length
    if len < cur
      @_buf = len > 0 ? @_buf[0, len] : ""
    elsif len > cur
      i = cur
      while i < len
        @_buf = @_buf + "\0"
        i += 1
      end
    end
    return len
  end

  def close
    @_closed_read = true
    @_closed_write = true
    return
  end

  def close_read
    @_closed_read = true
    return
  end

  def close_write
    @_closed_write = true
    return
  end

  # @return [Boolean]
  def closed?
    return @_closed_read && @_closed_write
  end

  # @return [Boolean]
  def closed_read?
    return @_closed_read
  end

  # @return [Boolean]
  def closed_write?
    return @_closed_write
  end

  private

  def check_readable
    raise "not opened for reading" if @_closed_read
  end

  def check_writable
    raise "not opened for writing" if @_closed_write
  end
end
