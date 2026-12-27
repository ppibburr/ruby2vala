


# @namespace Ruby
class Passwd  < RubyFullObject
  # @return [String]
  attr_accessor :name
  # @return [Integer]
  attr_accessor :uid
  # @return [Integer]
  attr_accessor :gid
  # @return [String]
  attr_accessor :gecos
  # @return [String]
  attr_accessor :dir
  # @return [String]
  attr_accessor :shell

  # @param name [String]
  # @param uid [Integer]
  # @param gid [Integer]
  # @param gecos [String]
  # @param dir [String]
  # @param shell [String]
  def initialize(name, uid, gid, gecos, dir, shell)
    @name = name
    @uid = uid
    @gid = gid
    @gecos = gecos
    @dir = dir
    @shell = shell
  end
end

# @namespace Ruby
class Group < RubyFullObject
  # @return [String]
  attr_accessor :name
  # @return [Integer]
  attr_accessor :gid

  # @param name [String]
  # @param gid [Integer]
  def initialize(name, gid)
    @name = name
    @gid = gid
  end
end

# @namespace Ruby
class Etc
  # @return [String?]
  def self.getlogin
    user = GLib::Environment.get_user_name
    return user if user != nil && user.length > 0
    return GLib::Environment.get_variable("LOGNAME") || GLib::Environment.get_variable("USER")
  end

  # @return [Integer]
  def self.nprocessors
    return GLib.get_num_processors
  end

  # @return [String]
  def self.systmpdir
    return GLib::Environment.get_tmp_dir
  end

  # @return [String]
  def self.sysconfdir
    dirs = GLib::Environment.get_system_config_dirs
    return dirs.length > 0 ? dirs[0] : "/etc"
  end

  # @param uid [Integer]
  # @return [Passwd]
  def self.getpwuid(uid = -1)
    puts "in getpwuid"
    target_uid = uid
    if target_uid < 0
      pwnam = getpwnam(GLib::Environment.get_user_name)
      return pwnam if pwnam != nil
      return Passwd.new(
        GLib::Environment.get_user_name,
        1000,
        1000,
        GLib::Environment.get_real_name,
        GLib::Environment.get_home_dir,
        GLib::Environment.get_variable("SHELL") || "/bin/sh"
      )
    end

    raw = ""
    if GLib::FileUtils.test("/etc/passwd", GLib::FileTest::IS_REGULAR) &&
       GLib::FileUtils.get_contents("/etc/passwd", raw)
      raw.split("\n").each do |line|
        next if line.length == 0 || line.start_with?("#")
        parts = line.split(":")
        if parts.length >= 7 && parts[2].to_i == target_uid
          return Passwd.new(parts[0], parts[2].to_i, parts[3].to_i, parts[4], parts[5], parts[6])
        end
      end
    end

    return Passwd.new(
      GLib::Environment.get_user_name,
      target_uid,
      target_uid,
      GLib::Environment.get_real_name,
      GLib::Environment.get_home_dir,
      GLib::Environment.get_variable("SHELL") || "/bin/sh"
    )
  end

  # @param name [String]
  # @return [Passwd?]
  def self.getpwnam(name)
    puts "in getpwnam"
    raw = ""
    if GLib::FileUtils.test("/etc/passwd", GLib::FileTest::IS_REGULAR) &&
       GLib::FileUtils.get_contents("/etc/passwd", raw)
      
      #puts "DEBUG: Passwd from parts begin"
      
      lines = raw.split("\n")
      lines.each do |line|
        next if line.length == 0 || line.start_with?("#")
        parts = line.split(":")
        if parts.length >= 7 && parts[0] == name
          #puts "DEBUG: Passwd from parts green"
          return Passwd.new(parts[0], parts[2].to_i, parts[3].to_i, parts[4], parts[5], parts[6])
        end
      end
    end

    if name == GLib::Environment.get_user_name
      return Passwd.new(
        name,
        1000,
        1000,
        GLib::Environment.get_real_name,
        GLib::Environment.get_home_dir,
        GLib::Environment.get_variable("SHELL") || "/bin/sh"
      )
    end
    
   # puts "DEBUG: Passwd - obviously name != get_user_name"
    
    return nil
  end

  # @param gid [Integer]
  # @return [Group?]
  def self.getgrgid(gid = -1)
    puts "in getgrgid"
    target_gid = gid >= 0 ? gid : getpwuid.gid
    raw = ""
    if GLib::FileUtils.test("/etc/group", GLib::FileTest::IS_REGULAR) &&
       GLib::FileUtils.get_contents("/etc/group", raw)
      lines = raw.split("\n")
      lines.each do |line|
        next if line.length == 0 || line.start_with?("#")
        parts = line.split(":")
        if parts.length >= 3 && parts[2].to_i == target_gid
          puts "have Group.new from parts"
          val = Group.new(parts[0], parts[2].to_i)
          puts "made Group"
          return val
        end
      end
    end
    return nil
  end

  # @param name [String]
  # @return [Group?]
  def self.getgrnam(name)
    puts "in getgrnam"
    raw = ""
    if GLib::FileUtils.test("/etc/group", GLib::FileTest::IS_REGULAR) &&
       GLib::FileUtils.get_contents("/etc/group", raw)
      lines=raw.split("\n")
      lines.each do |line|
        next if line.length == 0 || line.start_with?("#")
        parts = line.split(":")
        if parts.length >= 3 && parts[0] == name
          return Group.new(parts[0], parts[2].to_i)
        end
      end
    end
    return nil
  end
end
