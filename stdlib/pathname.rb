# @namespace Ruby
require 'io'
require "file" # file should pull IO
require "dir"
package "gio-2.0"

# @namespace Ruby
class Pathname < GLib::Object
  # @param path [String]
  def initialize(path)
    # @type [String]
    @_path = path
  end

  # @return [String]
  def to_s
    return @_path
  end

  # @return [String]
  def to_path
    return @_path
  end

  # @param other [String]
  # @return [Pathname]
  def join(other)
    return Pathname.new(File.join(@_path, other))
  end

  # @param other [String]
  # @return [Pathname]
  def /(other)
    return Pathname.new(File.join(@_path, other))
  end

  # @param other [String]
  # @return [Pathname]
  def +(other)
    return Pathname.new(File.join(@_path, other))
  end

  # @return [Pathname]
  def basename
    return Pathname.new(File.basename(@_path))
  end

  # @return [Pathname]
  def dirname
    return Pathname.new(File.dirname(@_path))
  end

  # @return [String]
  def extname
    return File.extname(@_path)
  end

  # @return [Boolean]
  def exist?
    return File.exist?(@_path)
  end

  # @return [Boolean]
  def directory?
    return Dir.exist?(@_path) # why cast needed ?
  end

  # @return [Boolean]
  def file?
    return GLib::FileUtils.test(@_path, GLib::FileTest::IS_REGULAR)
  end

  # @return [String]
  def read
    return File.read(@_path)
  end

  # @param content [String]
  # @return [Integer]
  def write(content)
    return File.write(@_path, content)
  end

  # @return [void]
  def mkpath
    GLib::DirUtils.create_with_parents(@_path, 0755)
  end

  # @return [void]
  def delete
    if directory?
      Dir.rmdir(@_path)
    else
      File.delete(@_path)
    end
  end

  # @return [Array<Pathname>]
  def children
    # @type [Array<Pathname>]
    out = []
    entries = Dir.entries(@_path)
    for name in entries
      next if name == "." || name == ".."
      out << Pathname.new(File.join(@_path, name))
    end
    return out
  end
end
