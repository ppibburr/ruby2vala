# @namespace Ruby

package "gio-2.0"

# @delegate DirBlockHandler
# @param dir [Dir]
# @return [Dynamic]
def dir_block_handler(dir); end

# @gobject
class Dir
  SEPARATOR = "/"

  # @param path [String]
  def initialize(path)
    @path = path
    @gfile = path.include?("://") ? GLib::File.new_for_uri(path) : GLib::File.new_for_path(path)
    @enum = @gfile.enumerate_children("standard::name,standard::type", GLib::FileQueryInfoFlags::NOFOLLOW_SYMLINKS)
    @closed = false
  end

  # @return [String]
  def path
    return @path
  end

  # @return [String?]
  def read
    return nil if @closed || @enum == nil
    info = @enum.next_file
    return nil if info == nil
    return info.get_name
  end

  # @return [void]
  def rewind
    return if @closed
    @enum.close if @enum != nil
    @enum = @gfile.enumerate_children("standard::name,standard::type", GLib::FileQueryInfoFlags::NOFOLLOW_SYMLINKS)
  end

  # @return [void]
  def close
    return if @closed
    @closed = true
    @enum.close if @enum != nil
  end

  # @param path [String]
  # @param &block [DirBlockHandler?]
  # @return [Dynamic]
  def self.open(path, &block)
    d = Dir.new(path)
    if block == nil
      return d
    end
    begin
      return yield(d)
    ensure
      d.close
    end
  end

  # @param path [String]
  # @return [Array<String>]
  def self.entries(path)
    res = [".", ".."]
    gf = path.include?("://") ? GLib::File.new_for_uri(path) : GLib::File.new_for_path(path)
    en = gf.enumerate_children("standard::name", GLib::FileQueryInfoFlags::NOFOLLOW_SYMLINKS)
    while true
      info = en.next_file
      break if info == nil
      res << info.get_name
    end
    en.close
    return res
  end

  # @param path [String]
  # @return [Array<String>]
  def self.children(path)
    res = []
    gf = path.include?("://") ? GLib::File.new_for_uri(path) : GLib::File.new_for_path(path)
    en = gf.enumerate_children("standard::name", GLib::FileQueryInfoFlags::NOFOLLOW_SYMLINKS)
    while true
      info = en.next_file
      break if info == nil
      res << info.get_name
    end
    en.close
    return res
  end

  # @param pattern [String]
  # @param base_dir [String]
  # @return [Array<String>]
  def self.glob(pattern, base_dir = ".")
    matches = []
    spec = GLib::PatternSpec.new(pattern)
    names = children(base_dir)
    i = 0
    while i < names.length
      name = names[i]
      if spec.match(CUInt >> name.length, name, nil)
        matches << (base_dir == "." ? name : "#{base_dir}/#{name}")
      end
      i += 1
    end
    return matches
  end

  # @param path [String]
  # @param mode [Integer]
  # @return [Integer]
  def self.mkdir(path, mode = 493)
    return Int >> GLib::DirUtils.create_with_parents(path, <<~VALA)
      (int) mode
    VALA
  end


  # @param path [String]
  # @return [Integer]
  def self.rmdir(path)
    return Int >> GLib::DirUtils.remove(path)
  end

  # @return [String]
  def self.pwd
    return GLib::Environment.get_current_dir
  end

  # @return [String]
  def self.getwd
    return pwd
  end

  # @param path [String]
  # @return [Integer]
  def self.chdir(path)
    return Int >> GLib::Environment.set_current_dir(path)
  end

  # @param path [String]
  # @return [Boolean]
  def self.exist?(path)
    gf = path.include?("://") ? GLib::File.new_for_uri(path) : GLib::File.new_for_path(path)
    return gf.query_file_type(GLib::FileQueryInfoFlags::NONE) == GLib::FileType::DIRECTORY
  end

  # @param path [String]
  # @return [Boolean]
  def self.exists?(path)
    return exist?(path)
  end
end
