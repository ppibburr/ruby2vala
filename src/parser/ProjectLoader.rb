# @namespace Ruby2Vala.Parser
package "src/parser/PrismLoader.vala"
package "src/ast/RbType.vala"
package "src/ast/IrNodes.vala"


class ProjectLoader < GLib::Object
  # @type [Boolean]
  attr_accessor :load_core

  # @param extra_include_dirs [Array<String>?]
  def initialize(extra_include_dirs = nil)
    # @type [Gee.HashSet<String>]
    @visited_files = Gee::HashSet.new
    # @type [Array<String>]
    @search_paths = []
    # @type [Ruby2Vala::Ir::Program]
    @root_program = Ruby2Vala::Ir::Program.new
    @load_core = true

    if extra_include_dirs != nil
      @search_paths.add_all(extra_include_dirs)
    end

    if GLib::FileUtils.test("stdlib", GLib::FileTest::IS_DIR)
      @search_paths << GLib::Path.build_filename(GLib::Environment.get_current_dir, "stdlib")
    end
  end

  # @throws GLib.Error
  # @param entry_file_path [String]
  # @return [Ruby2Vala.Ir.Program]
  def load_project(entry_file_path)
    @visited_files.clear
    # @type [Ruby2Vala::Ir::Program]
    @root_program = Ruby2Vala::Ir::Program.new
    @root_program.is_entry_file = true
    abs_entry = resolve_canonical_path(entry_file_path, GLib::Environment.get_current_dir)
    @root_program.file_path = abs_entry
    

    if @load_core
      try_attach_precompiled_lib("io")
      try_attach_precompiled_lib("file")
      try_attach_precompiled_lib("dir")
    end


    abs_entry = resolve_canonical_path(entry_file_path, GLib::Environment.get_current_dir)
    load_file_recursive(abs_entry, true)
    return @root_program
  end

  # @throws GLib.Error
  # @param abs_path [String]
  # @param is_entry [Boolean]
  # @return [void]
  def load_file_recursive(abs_path, is_entry)
    return if @visited_files.contains(abs_path)
    @root_program.loaded_files << abs_path
    @visited_files.add(abs_path)

    ruby_source = ""
    GLib::FileUtils.get_contents(abs_path, ruby_source)

    loader = PrismLoader.new
    # @type [Ruby2Vala::Ir::Program]
    file_prog = loader.parse_source(ruby_source, abs_path)
    file_dir = GLib::Path.get_dirname(abs_path)

    # 1. Recursively load all `require` / `require_relative` dependencies first
    r_idx = 0
    while r_idx < file_prog.requires.length
      req = file_prog.requires[r_idx]
      r_idx += 1
      next if try_attach_precompiled_lib(req)

      dep_path = find_required_file(req, file_dir)
      if dep_path == nil
        raise "Cannot find required Ruby file '#{req}' (required from #{abs_path})"
      end
      load_file_recursive(dep_path, false)
    end

    # 2. Merge `package` directives (deduplicated)
    p_idx = 0
    while p_idx < file_prog.packages.length
      pkg = file_prog.packages[p_idx]
      if !@root_program.packages.contains(pkg)
        @root_program.packages << pkg
      end
      p_idx += 1
    end

    # 3. Merge inline Vala blocks, classes, and top-level methods
    @root_program.top_level_inline_vala.add_all(file_prog.top_level_inline_vala)
    @root_program.classes.add_all(file_prog.classes)
    @root_program.top_level_methods.add_all(file_prog.top_level_methods)

    # 4. Only the entry file contributes top-level executable `main()` statements
    if is_entry
      @root_program.main_stmts.add_all(file_prog.main_stmts)
    end
  end

  # @param req [String]
  # @param current_dir [String]
  # @return [String?]
  def find_required_file(req, current_dir)
    candidate_name = req.end_with?(".rb") ? req : "#{req}.rb"

    local_path = GLib::Path.build_filename(current_dir, candidate_name)
    if GLib::FileUtils.test(local_path, GLib::FileTest::IS_REGULAR)
      return resolve_canonical_path(local_path, current_dir)
    end

    s_idx = 0
    while s_idx < @search_paths.length
      dir = @search_paths[s_idx]
      inc_path = GLib::Path.build_filename(dir, candidate_name)
      if GLib::FileUtils.test(inc_path, GLib::FileTest::IS_REGULAR)
        return resolve_canonical_path(inc_path, dir)
      end
      s_idx += 1
    end

    return nil
  end

  # @param vapi_path [String]
  # @return [String?]
  def find_so_for_vapi(vapi_path)
    dir = GLib::Path.get_dirname(vapi_path)
    base_name = GLib::Path.get_basename(vapi_path)
    stem = base_name.end_with?(".vapi") ? base_name[0, base_name.length - 5] : base_name

    plain_so = GLib::Path.build_filename(dir, "#{stem}.so")
    if GLib::FileUtils.test(plain_so, GLib::FileTest::IS_REGULAR)
      return plain_so
    end

    lib_so = GLib::Path.build_filename(dir, "lib#{stem}.so")
    if GLib::FileUtils.test(lib_so, GLib::FileTest::IS_REGULAR)
      return lib_so
    end

    return nil
  end

  # @param path [String]
  # @param base_dir [String]
  # @return [String]
  def resolve_canonical_path(path, base_dir)
    return path if GLib::Path.is_absolute(path)
    return GLib::Path.build_filename(base_dir, path)
  end

  # @param name [String]
  # @return [Boolean]
  def try_attach_precompiled_lib(name)
    stem = name.end_with?(".rb") ? name[0, name.length - 3] : name

    if (stem == "json" || stem == "optparse") then return true end;

    s_idx = 0
    while s_idx < @search_paths.length
      dir = @search_paths[s_idx]
      s_idx += 1

      vapi_path = GLib::Path.build_filename(dir, "#{stem}.vapi")
      next if !GLib::FileUtils.test(vapi_path, GLib::FileTest::IS_REGULAR)

      so_path = find_so_for_vapi(vapi_path)
      if so_path != nil
        deps_path = GLib::Path.build_filename(dir, "#{stem}.deps")
        if GLib::FileUtils.test(deps_path, GLib::FileTest::IS_REGULAR)
          begin
            deps_content = ""
            GLib::FileUtils.get_contents(deps_path, deps_content)
            lines = deps_content.split("\n")
            l_idx = 0
            while l_idx < lines.length
              dep = lines[l_idx].strip
              if dep.length > 0 && dep != "gee-0.8" && dep != "ruby_runtime" &&
                 !@root_program.packages.contains(dep)
                try_attach_precompiled_lib(dep)
                @root_program.packages << dep if !@root_program.packages.contains(dep)
              end
              l_idx += 1
            end
          rescue GLib::Error => e
          end
        end

        @root_program.packages << vapi_path if !@root_program.packages.contains(vapi_path)
        @root_program.shared_libs << so_path if !@root_program.shared_libs.contains(so_path)
        return true
      end

    end

    return false
  end
end
