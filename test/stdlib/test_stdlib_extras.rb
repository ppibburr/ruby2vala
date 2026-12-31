require "set"
require "pathname"
require "uri"

# note: Needed Ruby:: prefix

# 1. Set<T>
# @type [Ruby::Set<String>]
s1 = Set.new
s1.add("a")
s1 << "b"
s1.add("a")
raise "Set size/include failed" unless s1.size == 2 && s1.include?("a") && !s1.empty?

# @type [Ruby::Set<String>]
s2 = Set.new
s2.add("b")
s2.add("c")

## which, we can generically implement IFaceNAmeAsCall[] for classes like Set: Set[1,2,3]
 
u = s1 | s2
inter = s1 & s2
diff = s1 - s2
raise "Set ops failed" unless u.size == 3 && inter.size == 1 && inter.include?("b") && diff.size == 1 && diff.include?("a")

# 2. Pathname
tmp_dir = Pathname.new("/tmp/r2v_pathname_test")
tmp_dir.mkpath
f = tmp_dir / "hello.txt"
f.write("world")
raise "Pathname failed" unless f.exist? && f.file? && tmp_dir.directory? && f.read == "world" && f.extname == ".txt" && f.basename.to_s == "hello.txt"
f.delete
tmp_dir.delete

# 3. URI
uri = URI.parse("https://localhost:8443/docs/intro?lang=en#top")
raise "URI parse failed" unless uri.scheme == "https" && uri.host == "localhost" && uri.port == 8443 && uri.path == "/docs/intro" && uri.query == "lang=en" && uri.fragment == "top"

enc = URI.encode_www_form_component("hello world!")
dec = URI.decode_www_form_component(enc)
raise "URI encode/decode failed" unless dec == "hello world!"

puts "Stdlib extras (Set, Pathname, URI) passed!"
