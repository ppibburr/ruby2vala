require "fileutils"

R2V_BIN = "./build/ruby2vala"

STDLIB_SOURCES = %w[
  stdlib/io.rb stdlib/open3.rb stdlib/file.rb stdlib/dir.rb stdlib/set.rb
  stdlib/pathname.rb stdlib/uri.rb stdlib/time.rb stdlib/stringio.rb
  stdlib/base64.rb stdlib/csv.rb stdlib/socket.rb stdlib/aserver.rb
  stdlib/rack.rb stdlib/rack_app.rb stdlib/webrick.rb stdlib/ansi.rb
].freeze


def cli_flags
  flags = []
  flags << "--lean" if ENV["LEAN"] == "1"
  flags << "--core" if ENV["CORE"] == "1"
  flags << "--check" if ENV["CHECK"] == "1"
  flags
end

def consume_cli_args
  args = ARGV.drop(1)
  args.each { |arg| task(arg.to_sym) {} }
  args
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
      'stdlib/ansi.vala'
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

  sh({ "LEAN" => "1" },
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

def backup(path)
  FileUtils.mkdir_p("backup/#{File.dirname(path)}")
  existing = Dir.glob("backup/#{path}.backup.*").sort_by { |f| f.split(".").last.to_i }
  idx = existing.length

  if existing.length >= 5
    FileUtils.rm_f(existing[0])
    existing[1..].each_with_index do |f, ni|
      FileUtils.mv(f, f.sub(/\.\d+\z/, ".#{ni}"))
    end
    idx = 4
  end

  dest = "backup/#{path}.backup.#{idx}"
  if File.exist?(path)
    FileUtils.cp(path, dest)
    raise "Backup verification failed for #{path}!" unless FileUtils.compare_file(path, dest)
  end
end

def restore(path, idx = -1)
  if idx < 0
    existing = Dir.glob("backup/#{path}.backup.[0-9]").sort_by { |f| f.split(".").last.to_i }
    idx = existing.last.split(".").last.to_i unless existing.empty?
  end

  src = "backup/#{path}.backup.#{idx}"
  raise "No backup #{idx} found for #{path}" if idx < 0 || !File.exist?(src)

  FileUtils.cp(src, path)
  puts "Restored #{path} from #{src}"
end

# --- Build & Self-Hosting ---

desc "Transpile all src/**/*.rb files to .vala in LEAN mode"
task :emit_r2v do
  next unless File.executable?(R2V_BIN)
  Dir.glob("src/**/*.rb").sort.each do |rb_path|
    vala_path = rb_path.sub(/\.rb\z/, ".vala")
    backup(vala_path)
    sh({ "LEAN" => "1" }, R2V_BIN, "emit", rb_path, "-o", vala_path)
  end

  ansi_vala = "stdlib/ansi.vala"
  backup(ansi_vala) if File.exist?(ansi_vala)
  sh({ "LEAN" => "1" }, R2V_BIN, "emit", "stdlib/ansi.rb", "-o", ansi_vala)
end

desc "Build the ruby2vala compiler binary and shared runtime"
task :build do
  sync_meson_sources
  Rake::Task[:emit_r2v].invoke if File.executable?(R2V_BIN)
  sh({ "LEAN" => "1" }, "./bin/build.sh")
  build_runtime
end

desc "Rebuild only the shared runtime (libruby_runtime.so, .vapi, .gir, .rbs)"
task :runtime do
  build_runtime
end

desc "Emit a single self-hosted .rb file to its .vala counterpart (with backup)"
task :emit2src do
  args = consume_cli_args
  rb_path = args.last
  if rb_path
    raise "No such file: #{rb_path}" unless File.exist?(rb_path)
    vala_path = rb_path.sub(/\.rb\z/, ".vala")
    backup(vala_path)
    sh({ "LEAN" => "1" }, R2V_BIN, "--lean", "emit", File.expand_path(rb_path), "-o", File.expand_path(vala_path))
  elsif Rake.application.top_level_tasks != ["bootstrap"]
    raise "Usage: rake emit2src <src/file.rb>"
  end
end

desc "Rebuild compiler binary (optionally emitting a single .rb file first, with auto-restore on failure)"
task :bootstrap => [:emit2src] do
  unless system("./bin/build.sh")
    target_rb = ARGV.drop(1).last
    if target_rb && File.exist?(target_rb)
      target_vala = target_rb.sub(/\.rb\z/, ".vala")
      puts "Bootstrap build failed — auto-restoring #{target_vala} from backup..."
      restore(target_vala, -1)
    end
    abort("Bootstrap compilation failed.")
  end
end

desc "Restore a .vala file from backup/<path>.backup.N"
task :restore do
  args = consume_cli_args
  raise "Usage: rake restore <file.rb|file.vala> [index]" if args.empty?
  target = args[0].sub(/\.rb\z/, ".vala")
  idx = args[1] ? Integer(args[1]) : -1
  restore(target, idx)
  exit 0
end

# --- Standard Library ---

desc "Build all stdlib shared libraries"
task :stdlib => [:build] do
  STDLIB_SOURCES.each do |lib_rb|
    backup(lib_rb)
    build_stdlib_lib(lib_rb)
  end
end

desc "Build a single stdlib shared library (e.g., rake stdlibc stdlib/rack.rb)"
task :stdlibc do
  args = consume_cli_args
  lib_rb = args[0]
  raise "Usage: rake stdlibc <stdlib/file.rb>" unless lib_rb
  raise "No such file: #{lib_rb}" unless File.exist?(lib_rb)
  backup(lib_rb)
  build_stdlib_lib(lib_rb)
end

# --- Testing ---

desc "Run unit tests and sample integration suite"
task :test => [:stdlib] do
  Dir.glob("test/**/test_*.rb").sort.each do |test_rb|
    puts "\n=== Running unit test: #{test_rb} ==="
    sh R2V_BIN, "run", test_rb
  end

  build_stdlib_lib("samples/showcase_lib.rb")
  %w[samples/test_io_dir.rb samples/foo.rb samples/time.rb samples/showcase_app.rb samples/gio_inspector.rb].each do |sample|
    bin = compile_sample(sample)
    sh bin
  end

  sh R2V_BIN, "run", "samples/opts.rb", "--", "-o", "report.txt", "-v", "-n", "4", "main.rb", "lib.rb"
  compile_sample("samples/test.rb")
  
  sh({ "GI_EXTENSION_PATH" => "samples:stdlib" }, "rake", "ruby", "samples/mri_showcase.rb")
  
  Rake::Task[:declutter].invoke
end

desc "Full self-host build, stdlib build, and test suite"
task :all => [:test]

# --- CLI Convenience Tasks ---

desc "Transpile Ruby file to .vala (LEAN=1 supported)"
task :r2v do
  args = consume_cli_args
  src = args.last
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
  args = consume_cli_args
  src = args.last
  abort "Usage: rake r2vc <file.rb>" unless src && File.exist?(src)
  out = compile_sample(src)
  puts "Success: #{src} -> #{out}"
  exit 0
end

desc "Compile Ruby file to shared library in stdlib/"
task :r2vl do
  args = consume_cli_args
  src = args[0]
  abort "Usage: rake r2vl <file.rb>" unless src && File.exist?(src)
  build_stdlib_lib(src)
  exit 0
end

desc "Compile and execute a Ruby file"
task :r2ve do
  args = consume_cli_args
  src = args[0]
  abort "Usage: rake r2ve <file.rb> [args...]" unless src && File.exist?(src)
  out = compile_sample(src)
  sh out, *(args[1..] || [])
  exit 0
end

desc "Evaluate an inline Ruby snippet (e.g., rake e 'puts 1 + 2')"
task :e do
  args = consume_cli_args
  raw = args[0] or abort "Usage: rake e '<code>'"
  puts code = %("#{raw.gsub('"', '\"')}").undump

  src = "/tmp/r2v__e__#{Time.now.usec}.rb"
  File.write(src, "#{code}\n")
  out = src.sub(/\.rb\z/, "")

  sh R2V_BIN, src, "-o", "#{out}.rb.vala"
  puts File.read("#{out}.rb.vala")
  sh R2V_BIN, "build", src, "-o", out
  sh out
  exit 0
end

desc "Emit transpiled Vala code to stdout"
task :emit do
  args = consume_cli_args
  src = args.last
  abort "Usage: rake emit <file.rb>" unless src && File.exist?(src)
  sh R2V_BIN, *cli_flags, "emit", src
  exit 0
end

desc "Check Ruby syntax without emitting"
task :check do
  args = consume_cli_args
  src = args.last
  abort "Usage: rake check <file.rb>" unless src && File.exist?(src)
  sh R2V_BIN, *cli_flags, "--check", src
  exit 0
end

desc "Compile a Ruby file into a GI extension (~/.local/lib/r2v_gi)"
task :r2vx do
  args = consume_cli_args
  src = args.last
  abort "Usage: rake r2vx <file.rb>" unless src && File.exist?(src)
  sh R2V_BIN, "ext", src
  exit 0
end

desc "Install a compiled Ruby binary into R2V_BIN_PATH (~/.local/bin/r2v_bin)"
task :binx do
  args = consume_cli_args
  run = !!(args.delete("run") || args.delete("e"))
  src = args.last or abort "Usage: rake binx <file.rb> [run]"

  bin_dir = File.expand_path(ENV["R2V_BIN_PATH"] || "~/.local/bin/r2v_bin")
  FileUtils.mkdir_p(bin_dir)
  out = File.join(bin_dir, File.basename(src, ".rb"))

  sh R2V_BIN, "build", src, "-o", out
  sh out if run
  exit 0
end

desc "Run an MRI Ruby script with GI typelibs loaded"
task :r2v_gi do
  args = consume_cli_args
  script = args[0]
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
  sh env, "ruby", "-r#{File.join(stdlib_dir, 'ruby_gi.rb')}", script, *(args[1..] || [])

  exit 0
end

task :transpile => [:r2v]
task :compile   => [:r2vc]
task :library   => [:r2vl]
task :execute   => [:r2ve]
task :ruby      => [:r2v_gi]
task :extension => [:r2vx]

# --- Maintenance, Git & Packaging ---

desc "Remove compiled binaries and temporary .rb.vala artifacts"
task :declutter do
  Dir.glob("./**/*.rb").each do |f|
    stem = f.sub(/\.rb\z/, "")
    [stem, "#{f}.vala"].each do |artifact|
      next if !File.exist?(artifact) || File.directory?(artifact)
      FileUtils.rm_f(artifact)
      sh "git rm --ignore-unmatch -f #{artifact}"
    end
  end

  sh "git rm --ignore-unmatch -rf backup/" if File.exist?("backup/")

  Dir.glob("./*.{rb,vala}").each do |f|
    stem = f.sub(/\.(rb|vala)\z/, "")
    if File.exist?(stem) && !File.directory?(stem)
      FileUtils.rm_f(stem)
      sh "git rm --ignore-unmatch -f #{stem}"
    end
  end

  %w[./*.txt ./*.log ./*.rb.vala ./*.rb].each do |pattern|
    Dir.glob(pattern).each do |f|
      FileUtils.rm_f(f)
      sh "git rm --ignore-unmatch -f #{f}"
    end
  end
  
  %w{samples/libshowcase_lib.so samples/showcase_lib.vapi samples/showcase_lib.rbs samples/r2v_showcase_lib.h samples/Showcase-0.1.gir samples/Showcase-0.1.typelib}.each do |f|
    FileUtils.rm_f(f)
    sh "git rm --ignore-unmatch -f #{f}"
  end
end

desc "Clean generated build and stdlib artifacts"
task :clean do
  FileUtils.rm_rf("build")
  FileUtils.rm_f(Dir.glob("stdlib/*.{vapi,rbs,so,h,gir,typelib,deps}"))
end

desc "Stage, commit, and push repository changes"
task :git => [:declutter] do
  args = consume_cli_args
  msg = args[0] || "rake commit"

  sh "git add Rakefile README.md TODO.md meson.build src/ stdlib/ bin/ test/ vapi/ samples/"
  sh "git", "commit", "-m", msg
  sh "git push -u origin main"
end

desc "Create a clean source archive in ../"
task :tar => [:declutter] do
  stamp = Time.now.strftime("%Y%m%d_%M_%s")
  archive = "../ruby2vala-#{stamp}.tar.gz"
  sh "tar",
     "--exclude=./backup",
     "--exclude=./build",
     "--exclude=./.git",
     "--exclude=./*.rb", "--exclude=./*.vala",
     "--exclude=./*.txt", "--exclude=./*.log",
     "--exclude=*.tar.gz",
     "-czf", archive, "."
  puts "Created #{archive}"
end

task :wrk do
  args = consume_cli_args
  port = (args[0] ||= 9292).to_i
  workers = (args[1] ||= 4).to_i
  
  workers = 4 if workers < 1 || workers > 5
  port    = 9292 if port < 80
  
  
  sh R2V_BIN, "build", "#{o="samples/wrk_rack_server"}.rb", "-o", o
  sh o, port.to_s, workers.to_s
end

