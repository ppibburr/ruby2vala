package "gio-2.0"
package "json-glib-1.0"
require "open3"

# @param target_path [String]
# @return [String]
def inspect_path(target_path)
  gfile = GLib::File.new_for_path(target_path)
  exists = gfile.query_exists(nil)

  b = Json::Builder.new
  b.begin_object
  b.set_member_name("path")
  b.add_string_value(gfile.get_path || target_path)
  b.set_member_name("exists")
  b.add_boolean_value(exists)

  if exists
    info = gfile.query_info("standard::type,standard::size,standard::display-name",
                            GLib::FileQueryInfoFlags::NONE, nil)
    b.set_member_name("display_name")
    b.add_string_value(info.get_display_name)
    b.set_member_name("size")
    b.add_int_value(info.get_size)
    b.set_member_name("is_directory")
    b.add_boolean_value(info.get_file_type == GLib::FileType::DIRECTORY)
  end

  # Also gather `uname -s` via Open3.popen3
  kernel_name = ""
  Open3.popen3("uname -s") do |i, o, e, t|
    i.close
    kernel_name = o.read.strip
    t.value
  end
  b.set_member_name("kernel")
  b.add_string_value(kernel_name)
  b.end_object

  gen = Json::Generator.new
  gen.set_root(b.get_root)
  return gen.to_data(nil)
end

target = ARGV.length > 0 ? ARGV[0] : "Rakefile"
puts inspect_path(target)
