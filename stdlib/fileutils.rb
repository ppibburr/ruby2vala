# @namespace Ruby

class FileUtils
  # @param path [String]
  def self.mkdir_p path
    GLib::DirUtils.create_with_parents path, 777
  end
end


