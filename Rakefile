R2V_BIN = "./build/ruby2vala"

def cli_flags
  flags = []
  flags << "--lean" if ENV["LEAN"] == "1"
  flags << "--core" if ENV["CORE"] == "1"
  flags << "--check" if ENV["CHECK"] == "1"
  flags
end

def sync_meson_sources
  meson_path = "meson.build"
  old = File.read(meson_path)

  glob_list = lambda do |pattern|
    Dir.glob(pattern).sort.map { |f| "  '#{f}'," }.join("\n")
  end

  meson = <<~MESON.chomp
    sources = files(
      'src/main.vala',
      'src/bridge/prism_bridge.c',
      'src/ast/RbType.vala',
      'src/ast/IrNodes.vala',
      'src/parser/YardParser.vala',
      'src/parser/PrismLoader.vala',
      'src/parser/node_lower.vala',
      'src/sema/SymbolTable.vala',
      'src/sema/TypeAnalyzer.vala',
      'src/sema/call_inferer.vala',
      'src/runtime/RubyRuntime.vala',
      'src/runtime/RbValue.vala',
      'src/runtime/JsonObject.vala',
      'src/runtime/OptionParser.vala',
      'src/codegen/ValaEmitter.vala',
      'src/codegen/RbsEmitter.vala',
      'src/sema/RbsLoader.vala',
      'src/parser/ProjectLoader.vala',
      'src/sema/VapiLoader.vala',
    #{glob_list.call("src/codegen/core_call_emitters/*.vala")}
    #{glob_list.call("src/sema/core_inferers/*.vala")}
    #{glob_list.call("src/parser/core_lowerers/*.vala")}
    #{glob_list.call("src/language_features/*.vala")}
    )
  MESON


  File.write(meson_path, old.sub(/sources\s*=\s*files\(\n.*?\n\)/m, meson))
end

def build_runtime
  FileUtils.rm_f("stdlib/ruby_runtime.h")
  sh "valac",
     "src/runtime/RbValue.vala",
     "src/runtime/RubyRuntime.vala",
     "src/runtime/JsonObject.vala",
     "src/runtime/OptionParser.vala",
     "--gir=stdlib/RubyRuntime-0.1.gir",
     "--pkg", "gee-0.8",
     "--pkg", "glib-2.0",
     "--pkg", "gobject-2.0",
     "--pkg", "json-glib-1.0",
     "--library=ruby_runtime",
     "-H", "stdlib/r2v_ruby_runtime.h",
     "--vapi=stdlib/ruby_runtime.vapi",
     "-X", "-Istdlib",
     "-X", "-fPIC",
     "-X", "-shared",
     "-o", "stdlib/libruby_runtime.so"

  sh "g-ir-compiler",
     "--shared-library=stdlib/libruby_runtime.so",
     "stdlib/RubyRuntime-0.1.gir",
     "-o", "stdlib/RubyRuntime-0.1.typelib"

  sh({"LEAN" => "1" },
     R2V_BIN, "--lean", "rbs", "src/runtime/OptionParser.rb", "-o", "stdlib/ruby_runtime.rbs")
end

def build_stdlib_lib(rb_path)
  sh R2V_BIN, "lib", rb_path
end

def compile_sample(rb_path)
  out_bin = File.expand_path(rb_path).sub(/\.rb\z/, "")
  sh R2V_BIN, *cli_flags, "build", rb_path, "-o", out_bin
  out_bin
end

desc "Transpile all src/**/*.rb files to .vala in LEAN mode"
task :emit_r2v do
  next unless File.executable?(R2V_BIN)
  Dir.glob("src/**/*.rb").sort.each do |rb_path|
    vala_path = rb_path.sub(/\.rb\z/, ".vala")
    sh({ "LEAN" => "1" }, R2V_BIN, "emit", rb_path, "-o", vala_path)
  end
end

desc "Build the ruby2vala compiler binary and shared runtime"
task :build do
  sync_meson_sources
  Rake::Task[:emit_r2v].invoke if File.executable?(R2V_BIN)
  sh({ "LEAN" => "1" }, "./bin/build.sh")
  build_runtime
end

desc "Build core and explicit stdlib shared libraries"
task :stdlib => [:build] do
  %w[stdlib/file.rb stdlib/dir.rb stdlib/time.rb].each do |lib_rb|
    build_stdlib_lib(lib_rb)
  end
end

desc "Run unit tests and sample integration suite"
task :test => [:stdlib] do
  Dir.glob("test/**/test_*.rb").sort.each do |test_rb|
    puts "\n=== Running unit test: #{test_rb} ==="
    sh R2V_BIN, "run", test_rb
  end

  %w[samples/test_io_dir.rb samples/foo.rb samples/time.rb].each do |sample|
    bin = compile_sample(sample)
    sh bin
  end

  sh R2V_BIN, "run", "samples/opts.rb", "--", "-o", "report.txt", "-v", "-n", "4", "main.rb", "lib.rb"
  compile_sample("samples/test.rb")
end

desc "Full self-host build, stdlib build, and test suite"
task :all => [:test]

desc "Clean generated build and stdlib artifacts"
task :clean do
  FileUtils.rm_rf("build")
  FileUtils.rm_f(Dir.glob("stdlib/*.{vapi,rbs,so,h,gir,typelib,deps}"))
end

# --- CLI Convenience Tasks ---

desc "Transpile Ruby file to .vala (LEAN=1 supported)"
task :r2v do
  src = ARGV.last
  abort "Usage: rake r2v <file.rb>" unless src && File.exist?(src)
  if cli_flags.include?("--check")
    sh R2V_BIN, *cli_flags, src
  else
    out = "#{File.expand_path(src)}.vala"
    sh R2V_BIN, *cli_flags, src, "-o", out
    puts "Success: #{src} -> #{out}"
  end
  exit 0
end

desc "Compile Ruby file to native executable"
task :r2vc do
  src = ARGV.last
  abort "Usage: rake r2vc <file.rb>" unless src && File.exist?(src)
  out = compile_sample(src)
  puts "Success: #{src} -> #{out}"
  exit 0
end

desc "Compile Ruby file to shared library in stdlib/"
task :r2vl do
  src = ARGV[1]
  abort "Usage: rake r2vl <file.rb>" unless src && File.exist?(src)
  build_stdlib_lib(src)
  exit 0
end

desc "Compile and execute a Ruby file"
task :r2ve do
  src = ARGV[1]
  abort "Usage: rake r2ve <file.rb> [args...]" unless src && File.exist?(src)
  out = compile_sample(src)
  args = ARGV[2..] || []
  sh out, *args
  exit 0
end

desc "Emit transpiled Vala code to stdout"
task :emit do
  src = ARGV.last
  abort "Usage: rake emit <file.rb>" unless src && File.exist?(src)
  sh R2V_BIN, *cli_flags, "emit", src
  exit 0
end

desc "Check Ruby syntax without emitting"
task :check do
  src = ARGV.last
  abort "Usage: rake check <file.rb>" unless src && File.exist?(src)
  sh R2V_BIN, *cli_flags, "--check", src
  exit 0
end

desc "Compile a Ruby file into a GI extension (~/.local/lib/r2v_gi)"
task :r2vx do
  src = ARGV.last
  abort "Usage: rake r2vx <file.rb>" unless src && File.exist?(src)
  sh R2V_BIN, "ext", src
  exit 0
end

desc "Run an MRI Ruby script with GI typelibs loaded"
task :r2v_gi do
  script = ARGV[1]
  abort "Usage: rake ruby <script.rb> [args...]" unless script

  raw_ext = ENV["GI_EXTENSION_PATH"]
  raw_ext = "stdlib:~/.local/lib/r2v_gi" if raw_ext.nil? || raw_ext.empty?
  ext_dirs = raw_ext.split(":").reject(&:empty?).map { |d| File.expand_path(d) }
  stdlib_dir = File.expand_path("stdlib")
  all_dirs = ([stdlib_dir] + ext_dirs).uniq

  env = {
    "GI_EXTENSION_PATH" => all_dirs.join(":"),
    "GI_TYPELIB_PATH"   => (all_dirs + [ENV["GI_TYPELIB_PATH"]]).compact.join(":"),
    "LD_LIBRARY_PATH"   => (all_dirs + [ENV["LD_LIBRARY_PATH"]]).compact.join(":")
  }
  inc_flags = all_dirs.map { |d| "-I#{d}" }
  script_args = ARGV[2..] || []
  sh env, "ruby", *inc_flags, script, *script_args
  exit 0
end

task :transpile  => [:r2v]
task :compile    => [:r2vc]
task :library    => [:r2vl]
task :execute    => [:r2ve]
task :ruby       => [:r2v_gi]
task :extension  => [:r2vx]
