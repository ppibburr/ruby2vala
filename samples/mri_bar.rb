require 'ruby_gi'

# had to create toplevel Bar
module Bar
  # had to copy libbar.so and Bar-0.1.typelib to stdlib/ for the moment
  # maybe honour GI_EXTENSION_PATH enviroment variable (':' delimitter) defaulting to 'stdlib/:~/.local/lib/r2v_gi/' or something like that
  # as well as, if `ruby2vala lib source.rb` with no -o flag puts generate .so and .typelib and such into above path(s) by default, otherwise, dirname of -o /path/to/outputfile.so ?
  RubyGI::Loader.load_lib "Bar", self
end # maybe RubyGI.bind("Bar" [, ...]) # defaults placing Bar in toplevel

quux = Bar::Quux.new
Bar::Quux.perform quux
quux.other = "from mri"
puts quux.other
puts quux
