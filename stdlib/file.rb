# @namespace Ruby

require_relative "io"
package "gio-2.0"

# @delegate FileBlockHandler
# @param file [File]
# @return [Dynamic]
def file_block_handler(file); end

class File < IO
  SEPARATOR = "/"

  # @param path [String]
  # @param mode [String]
  def initialize(path, mode = "r")
    gfile = path.include?("://") ? GLib::File.new_for_uri(path) : GLib::File.new_for_path(path)

    io_stream = nil

    in_stream = nil

    out_stream = nil

   if mode.include?("+")
     io_stream = gfile.replace_readwrite(nil, false, GLib::FileCreateFlags::REPLACE_DESTINATION)
   elsif mode.include?("w")
     out_stream = gfile.replace(nil, false, GLib::FileCreateFlags::REPLACE_DESTINATION)
   elsif mode.include?("a")
     io_stream = gfile.open_readwrite
   else
     in_stream = gfile.read
   end

    super(in_stream, out_stream, io_stream)

    @path = path
    @mode = mode
    @gfile = gfile
  end


  # @return [GLib.File]
  def to_gfile
    return @gfile
  end

  # @return [String]
  def path
    p = @gfile.get_path
    return p != nil ? p : @path
  end

  # @return [String]
  def uri
    return @gfile.get_uri
  end

  # @return [String]
  def basename
    b = @gfile.get_basename
    return b != nil ? b : GLib::Path.get_basename(@path)
  end

  # @return [Integer]
  def size
    info = @gfile.query_info("standard::size", GLib::FileQueryInfoFlags::NONE)
    return info.get_size
  end

  # @return [Boolean]
  def exist?
    return @gfile.query_exists
  end

  # @return [Boolean]
  def directory?
    ftype = @gfile.query_file_type(GLib::FileQueryInfoFlags::NONE)
    return ftype == GLib::FileType::DIRECTORY
  end

  # @return [Boolean]
  def file?
    ftype = @gfile.query_file_type(GLib::FileQueryInfoFlags::NONE)
    return ftype == GLib::FileType::REGULAR
  end

  # @return [Boolean]
  def symlink?
    ftype = @gfile.query_file_type(GLib::FileQueryInfoFlags::NOFOLLOW_SYMLINKS)
    return ftype == GLib::FileType::SYMBOLIC_LINK
  end

  # @return [Integer]
  def mtime
    info = @gfile.query_info("time::modified", GLib::FileQueryInfoFlags::NONE)
    return Int >> info.get_attribute_uint64("time::modified")
  end

  # @param size [Integer]
  # @return [Integer]
  def truncate(size)
    raise IOError, "closed stream" if @closed
    flush
    sk = get_seekable
    if sk != nil
      sk.truncate(size)
    end
    return 0
  end

  # @param path [String]
  # @return [String]
  def self.read(path)
    f = File.new(path, "r")
    begin
      return f.read
    ensure
      f.close
    end
  end

  # @param path [String]
  # @param content [String]
  # @return [Integer]
  def self.write(path, content)
    f = File.new(path, "w")
    begin
      return f.write(content)
    ensure
      f.close
    end
  end

  # @param path [String]
  # @return [Array<String>]
  def self.readlines(path)
    f = File.new(path, "r")
    begin
      return f.readlines
    ensure
      f.close
    end
  end

  # @param path [String]
  # @return [Boolean]
  def self.exist?(path)
    gf = path.include?("://") ? GLib::File.new_for_uri(path) : GLib::File.new_for_path(path)
    return gf.query_exists
  end

  # @param path [String]
  # @return [Boolean]
  def self.exists?(path)
    return exist?(path)
  end

  # @param path [String]
  # @return [Boolean]
  def self.directory?(path)
    gf = path.include?("://") ? GLib::File.new_for_uri(path) : GLib::File.new_for_path(path)
    return gf.query_file_type(GLib::FileQueryInfoFlags::NONE) == GLib::FileType::DIRECTORY
  end

  # @param path [String]
  # @return [Boolean]
  def self.file?(path)
    gf = path.include?("://") ? GLib::File.new_for_uri(path) : GLib::File.new_for_path(path)
    return gf.query_file_type(GLib::FileQueryInfoFlags::NONE) == GLib::FileType::REGULAR
  end

  # @param path [String]
  # @return [Boolean]
  def self.symlink?(path)
    gf = path.include?("://") ? GLib::File.new_for_uri(path) : GLib::File.new_for_path(path)
    return gf.query_file_type(GLib::FileQueryInfoFlags::NOFOLLOW_SYMLINKS) == GLib::FileType::SYMBOLIC_LINK
  end

  # @param path [String]
  # @param suffix [String]
  # @return [String]
  def self.basename(path, suffix = "")
    b = GLib::Path.get_basename(path)
    if suffix.length > 0 && b.end_with?(suffix)
      return b[0, b.length - suffix.length]
    end
    return b
  end

  # @param path [String]
  # @return [String]
  def self.dirname(path)
    return GLib::Path.get_dirname(path)
  end

  # @param path [String]
  # @return [String]
  def self.extname(path)
    b = GLib::Path.get_basename(path)
    idx = b.rindex(".")
    return "" if idx <= 0
    return b[idx, b.length - idx]
  end

  # @param path [String]
  # @param dir [String]
  # @return [String]
  def self.expand_path(path, dir = "")
    base = dir.length > 0 ? dir : GLib::Environment.get_current_dir
    nobase = false
    nobase = true if (path.start_with?("/") || path.start_with?("~/"))
    f = GLib::File.parse_name(nobase ? path : "#{base}/#{path}")
    p = f.get_path
    return p != nil ? p : path
  end

  # @param *parts [String]
  # @return [String]
  def self.join(*parts)
    return "" if parts.size == 0
    acc = parts[0]
    i = 1
    while i < parts.size
      seg = parts[i]
      if acc.end_with?("/")
        acc = "#{acc}#{seg.start_with?("/") ? seg[1, seg.length - 1] : seg}"
      else
        acc = "#{acc}/#{seg.start_with?("/") ? seg[1, seg.length - 1] : seg}"
      end
      i += 1
    end
    return acc
  end

  # @param path [String]
  # @return [Integer]
  def self.delete(path)
    gf = path.include?("://") ? GLib::File.new_for_uri(path) : GLib::File.new_for_path(path)
    gf.delete
    return 1
  end

  # @param old_name [String]
  # @param new_name [String]
  # @return [Integer]
  def self.rename(old_name, new_name)
    src = old_name.include?("://") ? GLib::File.new_for_uri(old_name) : GLib::File.new_for_path(old_name)
    dst = new_name.include?("://") ? GLib::File.new_for_uri(new_name) : GLib::File.new_for_path(new_name)
    src.move(dst, GLib::FileCopyFlags::OVERWRITE)
    return 0
  end

  # @param src_path [String]
  # @param dst_path [String]
  # @return [Integer]
  def self.copy(src_path, dst_path)
    src = src_path.include?("://") ? GLib::File.new_for_uri(src_path) : GLib::File.new_for_path(src_path)
    dst = dst_path.include?("://") ? GLib::File.new_for_uri(dst_path) : GLib::File.new_for_path(dst_path)
    src.copy(dst, GLib::FileCopyFlags::OVERWRITE)
    return 0
  end

  # @param path [String]
  # @return [Integer]
  def self.size(path)
    gf = path.include?("://") ? GLib::File.new_for_uri(path) : GLib::File.new_for_path(path)
    info = gf.query_info("standard::size", GLib::FileQueryInfoFlags::NONE)
    return info.get_size
  end
  
  # @param path [String]
  # @param mode [String]
  # @param &block [FileBlockHandler?]
  # @return [Dynamic]
  def self.open(path, mode = "r", &block)
    f = File.new(path, mode)
    if block == nil
      return f
    end
    begin
      return yield(f)
    ensure
      f.close
    end
  end
end


