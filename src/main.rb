package "posix"
package "src/ast/RbType.vala"
package "src/ast/IrNodes.vala"
package "stdlib/ansi.vala"

class R2VDiagnostic
  # @return [String]
  attr_accessor :file
  # @return [Integer]
  attr_accessor :line
  # @return [Integer]
  attr_accessor :col
  # @return [Integer]
  attr_accessor :span_len
  # @return [String]
  attr_accessor :kind
  # @return [String]
  attr_accessor :stage
  # @return [String]
  attr_accessor :reason

  def initialize
    @file = ""
    @line = 0
    @col = 0
    @span_len = 1
    @kind = "error"
    @stage = "r2v"
    @reason = ""
  end
end

class CompileError
  # @param vala_code [String]
  # @param vala_line [Integer]
  # @return [Array<String>]
  def self.resolve_src_line(vala_code, vala_line)
    vlines = vala_code.split("\n")
    idx = vala_line - 1
    idx = vlines.length - 1 if idx >= vlines.length
    while idx >= 0
      ln = vlines[idx].strip
      if ln =~ /^\/\/ @src-line ([0-9]+) "(.*)"$/
        return [$2, $1]
      end
      idx -= 1
    end
    return ["", ""]
  end

  # Extract quoted identifier (`foo` or 'foo') from error message for caret alignment
  # @param reason [String]
  # @return [String]
  def self.extract_token(reason)
    if reason =~ /`([^'\n]+)'/
      return $1
    elsif reason =~ /'([^'\n]+)'/
      return $1
    end
    return ""
  end

  # @param stage [String]
  # @param raw_msg [String]
  # @param vala_code [String?]
  # @return [Array<R2VDiagnostic>]
  def self.parse_all(stage, raw_msg, vala_code = nil)
    diags = []
    lines = raw_msg.split("\n")
    i = 0
    while i < lines.length
      ln = lines[i].strip
      if ln =~ /^(.*?\.rb):([^:]+):([0-9]+):([0-9]+):\s*(.*)$/
        d = R2VDiagnostic.new
        d.file = $1
        d.kind = $2
        d.line = $3.to_i
        d.col = $4.to_i
        d.reason = $5
        d.stage = stage
        tok = extract_token(d.reason)
        d.span_len = tok.length > 0 ? tok.length : 1
        diags << d
      elsif ln =~ /^(.*?\.rb):([^:]+):([0-9]+):\s*(.*)$/
        d = R2VDiagnostic.new
        d.file = $1
        d.kind = $2
        d.line = $3.to_i
        d.reason = $4
        d.stage = stage
        tok = extract_token(d.reason)
        d.span_len = tok.length > 0 ? tok.length : 1
        diags << d
      elsif ln =~ /^.*?\/rb2v_[^:]+\.vala:([0-9]+)\.([0-9]+)-[0-9]+\.([0-9]+):\s*error:\s*(.*)$/
        v_line = $1.to_i
        c1 = $2.to_i
        c2 = $3.to_i
        d = R2VDiagnostic.new
        d.kind = "error"
        d.stage = stage
        d.reason = $4
        d.span_len = c2 >= c1 ? (c2 - c1 + 1) : 1
        if vala_code != nil
          mapped = resolve_src_line(vala_code, v_line)
          if mapped[0].length > 0
            d.file = mapped[0]
            d.line = mapped[1].to_i
          end
        end
        diags << d
      elsif ln =~ /^.*?\.vala\.c:([0-9]+):([0-9]+):\s*error:\s*(.*)$/
        d = R2VDiagnostic.new
        d.file = "generated C"
        d.line = $1.to_i
        d.col = $2.to_i
        d.kind = "cc error"
        d.stage = "cc"
        d.reason = $3
        diags << d
      end
      i += 1
    end
    return diags
  end

  # @param d [R2VDiagnostic]
  # @return [String]
  def self.render_one(d)
    msg = Ruby::Ansi::AnsiString.new
    msg.invert(" R2V ") << " "
    msg.cell(" #{d.kind} ", Ruby::Ansi::Color::WHITE, Ruby::Ansi::Color::RED) << " "

    if d.file.length > 0 && d.line > 0
      loc = d.col > 0 ? "#{d.file}:#{d.line}:#{d.col}" : "#{d.file}:#{d.line}"
      msg.bold(loc) << " "
    end

    msg.cell("[#{d.stage}]", Ruby::Ansi::Color::CYAN) << " #{d.reason}\n"

    if d.file.length > 0 && d.line > 0 && GLib::FileUtils.test(d.file, GLib::FileTest::IS_REGULAR)
      src = ""
      GLib::FileUtils.get_contents(d.file, src)
      slines = src.split("\n")

      if d.line - 1 >= 0 && d.line - 1 < slines.length
        bad_line = slines[d.line - 1]
        gutter = "#{d.line} |"
        msg << "  "
        msg.cell(gutter, Ruby::Ansi::Color::YELLOW) << " #{bad_line}\n"

        # Align caret column via explicit column or quoted token lookup on bad_line
        caret_col = d.col
        caret_len = d.span_len
        tok = extract_token(d.reason)
        if tok.length > 0
          idx = bad_line.index_of(tok)
          if idx >= 0
            caret_col = idx + 1
            caret_len = tok.length
          end
        end
        if caret_col <= 0
          stripped = bad_line.strip
          lead = bad_line.index_of(stripped)
          caret_col = lead >= 0 ? (lead + 1) : 1
          caret_len = stripped.length > 0 ? stripped.length : 1
        end

        pad_gutter = " " * gutter.length
        pad_col = " " * (caret_col - 1)
        tildes = caret_len > 1 ? ("~" * (caret_len - 1)) : ""
        msg << "  "
        msg.cell(pad_gutter, Ruby::Ansi::Color::YELLOW) << " #{pad_col}"
        msg.cell("^#{tildes}", Ruby::Ansi::Color::RED) << "\n"
      end
    end

    return msg.to_s
  end

  # @param stage [String]
  # @param raw_msg [String]
  # @param vala_code [String?]
  # @return [String]
  def self.format(stage, raw_msg, vala_code = nil)
    diags = parse_all(stage, raw_msg, vala_code)
    if diags.length == 0
      fallback = R2VDiagnostic.new
      fallback.stage = stage
      fallback.reason = raw_msg.strip
      return render_one(fallback)
    end

    out = Ruby::Ansi::AnsiString.new
    i = 0
    while i < diags.length
      out << render_one(diags[i])
      i += 1
    end
    if diags.length > 1
      out.bold("R2V: #{diags.length} errors found.") << "\n"
    end
    return out.to_s
  end
end



class R2V
  # @return [String?]
  def find_shared_runtime_so
    local_so = GLib::Path.build_filename(GLib::Environment.get_current_dir, "stdlib", "libruby_runtime.so")
    local_vapi = GLib::Path.build_filename(GLib::Environment.get_current_dir, "stdlib", "ruby_runtime.vapi")

    if GLib::FileUtils.test(local_so, GLib::FileTest::IS_REGULAR) &&
       GLib::FileUtils.test(local_vapi, GLib::FileTest::IS_REGULAR)
      return local_so
    end

    if GLib::FileUtils.test("/usr/local/lib/libruby_runtime.so", GLib::FileTest::IS_REGULAR) &&
       GLib::FileUtils.test("/usr/local/share/vala/vapi/ruby_runtime.vapi", GLib::FileTest::IS_REGULAR)
      return "/usr/local/lib/libruby_runtime.so"
    end

    return nil
  end

  # @return [Array<String>]
  # @return [Array<String>]
  def find_runtime_vala
    if GLib::FileUtils.test("src/runtime/RbValue.vala", GLib::FileTest::IS_REGULAR)
      return [
        "src/runtime/RbValue.vala",
        "src/runtime/RubyRuntime.vala",
        "src/runtime/JsonObject.vala",
        "src/runtime/OptionParser.vala"
      ]
    end
    return [
      "/usr/local/share/ruby2vala/RbValue.vala",
      "/usr/local/share/ruby2vala/RubyRuntime.vala",
      "/usr/local/share/ruby2vala/JsonObject.vala",
      "/usr/local/share/ruby2vala/OptionParser.vala"
    ]
  end

  # @return [String]
  def resolve_extension_dir
    ext_env = ENV["GI_EXTENSION_PATH"]
    if ext_env != nil && ext_env.length > 0
      parts = ext_env.split(":")
      first_dir = parts[0]
      if first_dir.start_with?("~/")
        return GLib::Path.build_filename(GLib::Environment.get_home_dir, first_dir[2, first_dir.length - 2])
      end
      return first_dir if first_dir.length > 0
    end
    return GLib::Path.build_filename(GLib::Environment.get_home_dir, ".local", "lib", "r2v_gi")
  end

  # @param path [String]
  # @return [String]
  def get_file_stem(path)
    base_name = GLib::Path.get_basename(path)
    dot = base_name.rindex(".")
    return dot > 0 ? base_name[0, dot] : base_name
  end

  def init_r2v
    Ruby2Vala::Sema::VapiLoader.init

    # 1. Language features (register specialized lowerers, inferers, and CallEmitters first)
    Ruby2Vala::CastLanguageFeature.new
    Ruby2Vala::ShellAndEnvLanguageFeature.new
    Ruby2Vala::FileTestLanguageFeature.new
    Ruby2Vala::ObjectMethodsLanguageFeature.new
    Ruby2Vala::ProcessLanguageFeature.new
    Ruby2Vala::RegexLanguageFeature.new
    Ruby2Vala::HashLanguageFeature.new
    Ruby2Vala::ExceptionLanguageFeature.new

    # 2. Core lowerers & semantic call inferers
    Ruby2Vala::Parser::RangeAndForLowerer.new
    Ruby2Vala::Sema::HashCallInferer.new
    Ruby2Vala::Sema::LastArgLambdaInjectionCallInferer.new
    Ruby2Vala::Sema::LoopCallInferer.new
    Ruby2Vala::AsyncLanguageFeature.new();
    Ruby2Vala::MethodLanguageFeature.new
    Ruby2Vala::Sema::PropertyCallInferer.new
    Ruby2Vala::Sema::ClassAsReceiverCallInferer.new
    Ruby2Vala::Sema::StringCallInferer.new
    Ruby2Vala::Sema::CoreCallInferer.new
    Ruby2Vala::Sema::CollectionsCallInferer.new

    # 3. Core call emitters (specific emitters first -> CoreCallEmitter strictly last)
    Ruby2Vala::Codegen::ValaEmitter::CallEmitter.register_core_emitters
  end


  def initialize
    @include_dirs = []
    @runtime_args = []
    # @type [String?]
    @output_path  = nil
    @input_path   = ""
    @check_only   = false
    @lean_mode    = false
    @command      = "emit"
    @is_lib       = false

    init_r2v
    # @type [Ruby2Vala::Parser::ProjectLoader]
    @project_loader = Ruby2Vala::Parser::ProjectLoader.new(@include_dirs)
  end

  # @return [void]
  def parse_options
    opts = OptionParser.new do |o|
      o.banner = "Usage: ruby2vala [options] [emit|build|run|lib|ext|rbs] <file.rb> [options] [-- args...]"
      o.on("-c", "--check", "Check Ruby syntax without transpiling") do
        @check_only = true
      end
      o.on("--lean", "Skip auto-loading core stdlib (file, dir)") do
        @lean_mode = true
      end
      o.on("--core", "Auto-load core stdlib (default)") do
        @lean_mode = false
      end
      o.on("-o", "--output PATH", "Output file path") do |path|
        @output_path = path
      end
      o.on("-I", "--include DIR", "Add include / extension search directory") do |dir|
        @include_dirs << dir
      end
      o.on("--tags", "List all supported YARD annotation tags and exit") do
        puts(Ruby2Vala::Parser::YardMeta.format_tags_help)
        GLib::Process.exit(0)
      end

      o.on("--lib LIB", "Link library") do |_lib|
      end
      o.on("-h", "--help", "Show this help message") do
        puts(opts)
        GLib::Process.exit(0)
      end
    end

    # Split `--` runtime arguments cleanly before OptionParser parses CLI flags
    cli_args = []
    i = 0
    while i < ARGV.length
      if ARGV[i] == "--"
        j = i + 1
        while j < ARGV.length
          @runtime_args << ARGV[j]
          j += 1
        end
        break
      end
      cli_args << ARGV[i]
      i += 1
    end

    begin
      rest = opts.parse!(cli_args)
      if rest.length < 1
        puts(opts)
        GLib::Process.exit(1)
      end

      first = rest[0]
      
      if first == "tags"
        puts(Ruby2Vala::Parser::YardMeta.format_tags_help)
        GLib::Process.exit(0)
      end

      if first == "emit" || first == "build" || first == "run" ||
         first == "lib" || first == "ext" || first == "extension" || first == "rbs"
        @command = first
        if rest.length < 2
          puts(opts)
          GLib::Process.exit(1)
        end
        @input_path = rest[1]
      else
        @input_path = first
      end
    rescue => e
      GLib.printerr("#{e.message}\n")
      puts(opts)
      GLib::Process.exit(1)
    end

    @is_lib = (@command == "lib" || @command == "ext" || @command == "extension" || @command == "rbs")
  end


  # @return [void]
  def resolve_extensions
    ext_env = ENV["GI_EXTENSION_PATH"]
    if ext_env != nil && ext_env.length > 0
      ext_parts = ext_env.split(":")
      ep_idx = 0
      while ep_idx < ext_parts.length
        ep_dir = ext_parts[ep_idx]
        if ep_dir.start_with?("~/")
          ep_dir = GLib::Path.build_filename(GLib::Environment.get_home_dir, ep_dir[2, ep_dir.length - 2])
        end
        if ep_dir.length > 0 && !@include_dirs.contains(ep_dir)
          @include_dirs << ep_dir
        end
        ep_idx += 1
      end
    else
      default_ext = resolve_extension_dir
      if !@include_dirs.contains(default_ext)
        @include_dirs << default_ext
      end
    end
  end

  # @param vala_code [String]
  # @return [void]
  def emit_output(vala_code)
    if @output_path != nil
      GLib::FileUtils.set_contents(@output_path, vala_code)
      puts("Emitted #{@output_path}")
    else
      print(vala_code)
    end
  end

  # @throws GLib.Error
  # @return [Ruby2Vala.Ir.Program]
  def load_and_parse
    @project_loader.load_core = !@lean_mode && !@is_lib
    program = @project_loader.load_project(@input_path)

    if @check_only
      puts("Syntax OK")
      GLib::Process.exit(0)
    end

    program.is_entry_file = !@is_lib
    return program
  end

  # @throws GLib.Error
  # @param program [Ruby2Vala.Ir.Program]
  # @return [String]
  def transpile(program)
    symtab = Ruby2Vala::Sema::SymbolTable.new
    Ruby2Vala::Sema::VapiLoader.load_packages_into(program.packages, symtab)

    analyzer = Ruby2Vala::Sema::TypeAnalyzer.new(symtab)
    analyzer.analyze(program)

    emitter = Ruby2Vala::Codegen::ValaEmitter.new(symtab)
    emitter.emit_line_directives = true#!@lean_mode
    return emitter.emit(program)
  end

  # @param stem [String]
  # @param pid_int [CInt]
  # @return [String]
  def resolve_target_out(stem, pid_int)
    return @output_path if @output_path != nil

    if @command == "ext" || @command == "extension"
      ext_dir = resolve_extension_dir
      GLib::DirUtils.create_with_parents(ext_dir, 0755)
      return GLib::Path.build_filename(ext_dir, "lib#{stem}.so")
    elsif @is_lib
      src_dir = GLib::Path.get_dirname(@input_path)
      return GLib::Path.build_filename(src_dir, "lib#{stem}.so")
    elsif @command == "run"
      return GLib::Path.build_filename(GLib::Environment.get_tmp_dir, "rb2v_#{stem}_#{pid_int}")
    end
    return stem
  end

  # @param program [Ruby2Vala.Ir.Program]
  # @param stem [String]
  # @return [String]
  def resolve_gir_namespace(program, stem)
    ns_name = stem[0, 1].upcase + stem[1, stem.length - 1]
    c_idx = 0
    while c_idx < program.classes.length
      cls_ns = program.classes[c_idx].namespace_name
      if cls_ns != nil && cls_ns.length > 0
        return cls_ns == "Ruby" ? "Ruby#{stem[0, 1].upcase}#{stem[1, stem.length - 1]}" : cls_ns
      end
      c_idx += 1
    end
    return ns_name
  end

  # @param program [Ruby2Vala.Ir.Program]
  # @param vala_code [String]
  # @param stem [String]
  # @param target_out [String]
  # @param pid_int [CInt]
  # @return [void]
  def compile_vala(program, vala_code, stem, target_out, pid_int)
    temp_vala = GLib::Path.build_filename(GLib::Environment.get_tmp_dir, "rb2v_#{stem}_#{pid_int}.vala")
    GLib::FileUtils.set_contents(temp_vala, vala_code)

    valac_cmd = ["valac", temp_vala, "--pkg", "gee-0.8"]

    shared_rt_so = find_shared_runtime_so
    use_shared_rt = (shared_rt_so != nil)

    if use_shared_rt && shared_rt_so != nil
      rt_dir = GLib::Path.get_dirname(shared_rt_so)
      valac_cmd << "--vapidir"
      valac_cmd << rt_dir
      valac_cmd << "--pkg"
      valac_cmd << "ruby_runtime"
      valac_cmd << "--pkg"
      valac_cmd << "json-glib-1.0"      

      if !program.shared_libs.contains(shared_rt_so)
        program.shared_libs << shared_rt_so
      end
    else
      rt_files = find_runtime_vala
      k = 0
      while k < rt_files.length
        valac_cmd << rt_files[k]
        k += 1
      end
    end

    # @type [Array<String>]
    vapi_dirs = []
    # @type [Array<String>]
    external_pkgs = []

    p_idx = 0
    while p_idx < program.packages.length
      pkg = program.packages[p_idx]
      if pkg.end_with?(".vapi")
        vdir = GLib::Path.get_dirname(pkg)
        vstem = get_file_stem(pkg)
        if !vapi_dirs.contains(vdir)
          vapi_dirs << vdir
          valac_cmd << "--vapidir"
          valac_cmd << vdir
        end
                valac_cmd << "--pkg"
        valac_cmd << vstem
      elsif pkg.end_with?(".vala")
        valac_cmd << pkg
      else
        external_pkgs << pkg
        valac_cmd << "--pkg"
        valac_cmd << pkg
      end
      p_idx += 1
    end

    out_dir = GLib::Path.get_dirname(target_out)
    gir_name = ""
    gir_path = ""
    typelib_path = ""

    if @is_lib
      ns_name = resolve_gir_namespace(program, stem).gsub(".", "")
      gir_name = "#{ns_name}-0.1.gir"
      gir_path = GLib::Path.build_filename(out_dir, gir_name)
      typelib_path = GLib::Path.build_filename(out_dir, "#{ns_name}-0.1.typelib")


      valac_cmd << "--library=#{stem}"
      valac_cmd << "-H"
      valac_cmd << GLib::Path.build_filename(out_dir, "r2v_#{stem}.h")
      valac_cmd << "--vapi=#{GLib::Path.build_filename(out_dir, "#{stem}.vapi")}"
      valac_cmd << "--gir=#{gir_name}"
      valac_cmd << "-X"
      valac_cmd << "-I#{out_dir}"
      valac_cmd << "-X"
      valac_cmd << "-fPIC"
      valac_cmd << "-X"
      valac_cmd << "-shared"
    end

    # @type [Array<String>]
    linked_dirs = []
    s_idx = 0
    while s_idx < program.shared_libs.length
      so_path = program.shared_libs[s_idx]
      lib_dir = GLib::Path.get_dirname(so_path)
      base_so = GLib::Path.get_basename(so_path)

      if !linked_dirs.contains(lib_dir)
        linked_dirs << lib_dir
        valac_cmd << "-X"
        valac_cmd << "-I#{lib_dir}"
        valac_cmd << "-X"
        valac_cmd << "-L#{lib_dir}"
        valac_cmd << "-X"
        valac_cmd << "-Wl,-rpath,#{lib_dir}"
      end
      valac_cmd << "-X"
      valac_cmd << "-l:#{base_so}"
      s_idx += 1
    end

    valac_cmd << "-o"
    valac_cmd << target_out

    puts("R2V (bootstrapped main.rb) - #{valac_cmd.join(" ")}")
    # @type [CInt]
    exit_status = 0
    # @type [String]
    stde = nil
    GLib::Process.spawn_sync(nil, valac_cmd.to_array, nil, GLib::SpawnFlags::SEARCH_PATH, nil, nil, stde, exit_status)
    GLib::FileUtils.unlink(temp_vala)

    if exit_status != 0
      GLib.printerr("#{stde}\n") if stde != nil && ENV["R2V_DEBUG"] != nil
      GLib.printerr(CompileError.format("valac", stde ? stde : "valac compilation failed", vala_code))
      GLib::Process.exit(1)
    end


    if @is_lib
      write_deps(out_dir, stem, use_shared_rt, external_pkgs)
      rbs_path = GLib::Path.build_filename(out_dir, "#{stem}.rbs")
      GLib::FileUtils.set_contents(rbs_path, Ruby2Vala::Codegen::RbsEmitter.new.emit(program))

      compile_gir(out_dir, target_out, gir_name, gir_path, typelib_path, vapi_dirs, shared_rt_so)
    end
  end

  # @param out_dir [String]
  # @param stem [String]
  # @param use_shared_rt [Boolean]
  # @param external_pkgs [Array<String>]
  # @return [void]
  def write_deps(out_dir, stem, use_shared_rt, external_pkgs)
    deps_path = GLib::Path.build_filename(out_dir, "#{stem}.deps")
    deps_lines = ["gee-0.8"]
    deps_lines << "ruby_runtime" if use_shared_rt

    e_idx = 0
    while e_idx < external_pkgs.length
      ep = external_pkgs[e_idx]
      deps_lines << ep if !deps_lines.contains(ep)
      e_idx += 1
    end

    GLib::FileUtils.set_contents(deps_path, "#{deps_lines.join("\n")}\n")
  end

  # @param out_dir [String]
  # @param target_out [String]
  # @param gir_name [String]
  # @param gir_path [String]
  # @param typelib_path [String]
  # @param vapi_dirs [Array<String>]
  # @param shared_rt_so [String?]
  # @return [void]
  def compile_gir(out_dir, target_out, gir_name, gir_path, typelib_path, vapi_dirs, shared_rt_so)
    if gir_name != gir_path && GLib::FileUtils.test(gir_name, GLib::FileTest::IS_REGULAR)
      gir_xml = ""
      GLib::FileUtils.get_contents(gir_name, gir_xml)
      GLib::FileUtils.set_contents(gir_path, gir_xml)
      GLib::FileUtils.unlink(gir_name)
    end

    return if !GLib::FileUtils.test(gir_path, GLib::FileTest::IS_REGULAR)

    gir_cmd = ["g-ir-compiler", "--includedir=#{out_dir}"]
    v_idx = 0
    while v_idx < vapi_dirs.length
      vdir = vapi_dirs[v_idx]
      gir_cmd << "--includedir=#{vdir}" if vdir != out_dir
      v_idx += 1
    end

    if shared_rt_so != nil
      rt_dir = GLib::Path.get_dirname(shared_rt_so)
      gir_cmd << "--includedir=#{rt_dir}" if rt_dir != out_dir && !vapi_dirs.contains(rt_dir)
    end

    gir_cmd << "--shared-library=#{target_out}"
    gir_cmd << gir_path
    gir_cmd << "-o"
    gir_cmd << typelib_path

    puts("R2V (GIR) - #{gir_cmd.join(" ")}")
    # @type [CInt]
    gir_status = 0
    GLib::Process.spawn_sync(nil, gir_cmd.to_array, nil, GLib::SpawnFlags::SEARCH_PATH, nil, nil, nil, gir_status)
    if gir_status != 0
      GLib.printerr("g-ir-compiler failed.\n")
      GLib::Process.exit(1)
    end
  end

  # @param target_out [String]
  # @return [void]
  def execute_binary(target_out)
    run_argv = [target_out]
    r_idx = 0
    while r_idx < @runtime_args.length
      run_argv << @runtime_args[r_idx]
      r_idx += 1
    end

    # @type [CInt]
    run_status = 0
    GLib::Process.spawn_sync(nil, run_argv.to_array, nil, 0, nil, nil, nil, run_status)
    GLib::FileUtils.unlink(target_out)

    code = GLib::Process.if_exited(run_status) ? GLib::Process.exit_status(run_status) : 1
    GLib::Process.exit(CInt >> code)
  end

  # @return [void]
  def run
    parse_options
    resolve_extensions

    begin
      program = load_and_parse
      
      if @is_lib && @input_path != nil
        stem = get_file_stem(@input_path)
        out_dir = (@output_path != nil && @output_path.end_with?("/")) ? @output_path : "stdlib"
        ["#{stem}.vapi", "#{stem}.rbs", "r2v_#{stem}.h", "#{stem}.h", "lib#{stem}.so", "#{stem}.so"].each do |fname|
          p = GLib::Path.build_filename(out_dir, fname)
          GLib::FileUtils.unlink(p) if GLib::FileUtils.test(p, GLib::FileTest::IS_REGULAR)
        end
      end


      
      vala_code = transpile(program)
      
      if @command == "rbs"
       rbs_code = Ruby2Vala::Codegen::RbsEmitter.new.emit(program)
       emit_output(rbs_code)
       GLib::Process.exit(0)
     end

      
      if @command == "emit"
        emit_output(vala_code)
        GLib::Process.exit(0)
      end

      stem = get_file_stem(@input_path)
      
      
      pid_int = CInt >> Process.pid
      target_out = resolve_target_out(stem, pid_int)

      compile_vala(program, vala_code, stem, target_out, pid_int)

      if @command == "run"
        execute_binary(target_out)
      end

      Ruby2Vala.debug(Ruby2Vala.debug_level, "R2V", "Built #{target_out}\n")
    rescue => e
      puts CompileError.format("r2v", e.message)
      
      Process.exit(1);
    end
  end
end

c = R2V.new
c.run

