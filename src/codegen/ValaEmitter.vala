namespace Ruby2Vala {
  internal static string escape_vala_ident (string name) {
    switch (name) {
    case "abstract":
    case "as":
    case "async":
    case "base":
    case "bool":
    case "break":
    case "case":
    case "catch":
    case "char":
    case "class":
    case "const":
    case "construct":
    case "continue":
    case "default":
    case "delegate":
    case "delete":
    case "do":
    case "double":
    case "dynamic":
    case "else":
    case "enum":
    case "errordomain":
    case "extern":
    case "false":
    case "finally":
    case "float":
    case "for":
    case "foreach":
    case "get":
    case "if":
    case "in":
    case "inline":
    case "int":
    case "int8":
    case "int16":
    case "int32":
    case "int64":
    case "interface":
    case "internal":
    case "is":
    case "lock":
    case "long":
    case "namespace":
    case "new":
    case "null":
    case "out":
    case "override":
    case "owned":
    case "params":
    case "private":
    case "protected":
    case "public":
    case "ref":
    case "requires":
    case "return":
    case "sealed":
    case "set":
    case "short":
    case "signal":
    case "sizeof":
    case "static":
    case "string":
    case "struct":
    case "switch":
    case "this":
    case "throw":
    case "throws":
    case "true":
    case "try":
    case "typeof":
    case "uchar":
    case "uint":
    case "uint8":
    case "uint16":
    case "uint32":
    case "uint64":
    case "ulong":
    case "unowned":
    case "ushort":
    case "using":
    case "value":
    case "var":
    case "virtual":
    case "void":
    case "volatile":
    case "weak":
    case "while":
    case "yield":
      return @"@$name";

    default:
      return name;
    }
  }

}
namespace Ruby2Vala.Codegen {
  public class StringBuilder : Object {
    private GLib.StringBuilder _sb;

    public StringBuilder(string str = "") {
      _sb = new GLib.StringBuilder(str);
    }

    public void append (string val) {
      _sb.append(val);
    }

    public void erase (ssize_t pos = 0, ssize_t len = -1) {
      _sb.erase(pos, len);
    }

    public string to_string () {
      return _sb.str;
    }

    public string str {
      get {
        return _sb.str;
      }
    }
  }

  public class ValaEmitter : Object {
    private StringBuilder sb = new StringBuilder();
    public bool emit_line_directives { get; set; default = true; }
    private int _last_emitted_line = -1;
    private string? _last_emitted_file = null;
    
    internal int indent_level = 0;
    internal int temp_counter = 0;
    internal string? current_match_var = null;
    internal int match_counter = 0;
    internal Ir.ClassDecl? current_class = null;
    private Gee.ArrayList<string> pre_stmts = new Gee.ArrayList<string> ();
    public Sema.SymbolTable symtab {get; construct set;}
    private bool hoist_ctor_super = false;
    private int ctor_super_arity = 0;
    internal bool in_closure_body = false;
    internal RbType? closure_return_type = null;
    internal string? active_map_out_var = null;
    internal bool active_map_is_vala_array = false;
    internal string? active_select_out_var = null;
    internal string? active_select_item_var = null;
    internal bool active_select_is_vala_array = false;
    internal string? active_loop_break_var = null;
    internal string? active_try_ret_var = null;
    internal string? active_try_has_ret_var = null;
    internal bool active_try_needs_break = false;
    internal string? last_hoisted_try_ret_var = null;
    public ValaEmitter(Sema.SymbolTable st) {
      Object(symtab : st);
    }

    private bool _suppress_line_directives = false;

    private void emit_source_line (Ir.Node? node) {
      //if (!emit_line_directives || _suppress_line_directives || node == null || node.line <= 0) stderr.printf("NO_EMIT_SRC_LINE: %d (%s)\n", node.line, node.get_type().name());
      if (!emit_line_directives || _suppress_line_directives || node == null || node.line <= 0) return;

      var file = node.source_file ?? current_program_file;
            //if (file == null || file.length == 0 || file == "<eval>") {
        //      stderr.printf("NO_EMIT_SRC_LINE: %d\n", node.line);
            //} else { stderr.printf("EMIT_SRC_LINE: %d\n", node.line);}
      if (file == null || file.length == 0 || file == "<eval>") return;
      if (node.line == _last_emitted_line && file == _last_emitted_file) return;
      _last_emitted_line = node.line;
      _last_emitted_file = file;
      var esc = file.replace("\\", "\\\\").replace("\"", "\\\"");
      sb.append(@"// @src-line $(node.line) \"$esc\"\n");
    }


    private void collect_ctor_supers (Ir.Block? block, Gee.ArrayList<Ir.SuperExpr> out_list, bool is_nested, ref bool any_nested) {
      if (block == null) return;

      foreach (var stmt in block.statements) {
        if (stmt is Ir.ExprStmt) {
          var es = (Ir.ExprStmt) stmt;

          if (es.expr is Ir.SuperExpr) {
            out_list.add((Ir.SuperExpr) es.expr);

            if (is_nested) any_nested = true;
          }
        }
        else if (stmt is Ir.IfStmt) {
          var ifs = (Ir.IfStmt) stmt;
          collect_ctor_supers(ifs.then_block, out_list, true, ref any_nested);
          collect_ctor_supers(ifs.else_block, out_list, true, ref any_nested);
        }
        else if (stmt is Ir.CaseStmt) {
          var cs = (Ir.CaseStmt) stmt;

          foreach (var br in cs.branches) {
            collect_ctor_supers(br.body, out_list, true, ref any_nested);
          }
          collect_ctor_supers(cs.else_block, out_list, true, ref any_nested);
        }
      }
    }

    private bool stmt_contains_super (Ir.Stmt stmt) {
      var list = new Gee.ArrayList<Ir.SuperExpr> ();
      bool nested = false;
      var tmp_blk = new Ir.Block();
      tmp_blk.statements.add(stmt);
      collect_ctor_supers(tmp_blk, list, false, ref nested);
      return list.size > 0;
    }

internal Ir.PropertyDecl? find_property_in_hierarchy(Ir.ClassDecl? cls, string name, Gee.HashSet<string>? visited = null) {
      if (cls == null) return null;
      var seen = visited ?? new Gee.HashSet<string> ();
      if (seen.contains(cls.name)) return null;
      seen.add(cls.name);

      foreach (var p in cls.properties) {
        if (p.name == name) return p;
      }

      foreach (var iface in cls.interfaces) {
        if (symtab.classes.has_key(iface)) {
          var found = find_property_in_hierarchy(symtab.classes[iface].decl, name, seen);
          if (found != null) return found;
        }
      }

      if (cls.super_class != null && symtab.classes.has_key(cls.super_class)) {
        return find_property_in_hierarchy(symtab.classes[cls.super_class].decl, name, seen);
      }
      return null;
    }

    internal bool is_auto_accessor_property (Ir.ClassDecl? cls, string name) {
      var prop = find_property_in_hierarchy(cls, name);
      return(prop != null && prop.has_getter && prop.has_setter);
    }

   internal bool in_r2v_main_run = false;

   private string format_target_var (Ir.AssignTargetKind kind, string ruby_name) {
     if (kind == Ir.AssignTargetKind.IVAR) {
       var raw = ruby_name.substring(1);
       if (current_class == null) {
         return in_r2v_main_run ? @"this._$raw" : @"R2VMain.instance._$raw";
       }
       return (current_class.is_struct || is_auto_accessor_property(current_class, raw))
              ? @"this.$(escape_vala_ident (raw))"
              : @"this._$raw";

     }

     if (kind == Ir.AssignTargetKind.CVAR) {
       return "_s_" + ruby_name.substring(2);
     }
     return escape_vala_ident(ruby_name);
   }


    internal string qualify_class_name (string name) {
      if (!name.contains(".") && symtab.classes.has_key(name)) {
        var decl = symtab.classes[name].decl;
        if (decl.namespace_name != null && decl.namespace_name.length > 0 && !decl.name.contains(".")) {
          return @"$(decl.namespace_name).$(decl.name)";
        }
        return decl.name;
      }
      return name;
    }
    
   internal string render_async_helper_body (string func_name, string param_decl, Ir.Block body, string gen_var) {
     var saved_sb = sb;
     var saved_pre = pre_stmts;
     int saved_indent = indent_level;
     var prev_in_closure = in_closure_body;
     var prev_ret_type = closure_return_type;
     var prev_map = active_map_out_var;
     var prev_sel = active_select_out_var;

     in_closure_body = false;
     closure_return_type = new RbType(TypeKind.VOID);
     active_map_out_var = null;
     active_select_out_var = null;

     sb = new StringBuilder();
     pre_stmts = new Gee.ArrayList<string> ();
     indent_level = 0;

     emit_line(@"public static async void $func_name ($param_decl) {");
     indent_level++;
     emit_line("try {");
     indent_level++;

     emit_stmt_list(body.statements);

     indent_level--;
     emit_line("} catch (GLib.Error _e) {");
     indent_level++;
     emit_line(@"$gen_var.fail (_e);");
     indent_level--;
     emit_line("} finally {");
     indent_level++;
     emit_line(@"$gen_var.finish ();");
     indent_level--;
     emit_line("}");
     indent_level--;
     emit_line("}");

     var result = sb.str;

     sb = saved_sb;
     pre_stmts = saved_pre;
     indent_level = saved_indent;
     in_closure_body = prev_in_closure;
     closure_return_type = prev_ret_type;
     active_map_out_var = prev_map;
     active_select_out_var = prev_sel;

     return result;
   }
      
    private Gee.HashSet<string> emitted_gir_namespaces = new Gee.HashSet<string> ();

    private void emit_namespace_open (string ns) {
      if (ns.contains(".") && !emitted_gir_namespaces.contains(ns)) {
        emitted_gir_namespaces.add(ns);
        var gir_ns = ns.replace(".", "");
        emit_line(@"[CCode (gir_namespace = \"$gir_ns\", gir_version = \"0.1\")]");
      }
      emit_line(@"namespace $ns {");
      indent_level++;
    }
      

    public string emit (Ir.Program program) {
      current_program_file = program.file_path;
      _last_emitted_line = -1;
      _last_emitted_file = null;
      
      extra_top_level_defs.clear();
      sb.erase();
      indent_level = 0;
      temp_counter = 0;
      call_emit_cache.clear();


      emit_line("// Generated by ruby2vala");
      emit_line("using Gee;");
      emit_line("using RubyRuntime;");
      bool has_ruby_ns = false;
      foreach (var entry in symtab.classes.entries) {
        var ns = entry.value.decl.namespace_name;
        if (ns == "Ruby" || (ns != null && ns.has_prefix("Ruby."))) {
          has_ruby_ns = true;
          break;
        }
      }
      if (has_ruby_ns && Environment.get_variable("LEAN") != "1") {
        emit_line("using Ruby;");
      }



      emit_line("");

      var self_namespaces = new Gee.HashSet<string> ();
      foreach (var cls in program.classes) {
          if (cls.namespace_name != null && cls.namespace_name.length > 0) {
              self_namespaces.add (cls.namespace_name);
          }
      }

      var used_namespaces = new Gee.HashSet<string> ();
      foreach (var cls in program.classes) {
          if (cls.namespace_name != null && cls.namespace_name.length > 0 &&
              !self_namespaces.contains (cls.namespace_name) && !used_namespaces.contains (cls.namespace_name)) {
              used_namespaces.add (cls.namespace_name);
              emit_line (@"using $(cls.namespace_name);");
          }
      }

      emit_line("");

      // 0. Emit Delegates inside their namespace (or at top-level if none) [line 348]
      foreach (var gm in program.top_level_methods) {
        if (!gm.is_delegate || gm.is_external) continue;
        var param_strs = new Gee.ArrayList<string> ();

        foreach (var p in gm.params) {
          param_strs.add(@"$(p.rb_type.to_vala_type ()) $(escape_vala_ident (p.name))");
        }
        string del_name = gm.delegate_type_name ?? gm.name;
        //string del_line = @"public delegate $(gm.return_type.to_vala_type ()) $del_name ($(string.joinv (", ", param_strs.to_array ())));";
        string del_throws = gm.can_throw ? " throws GLib.Error" : "";
        string del_line = @"public delegate $(gm.return_type.to_vala_type ()) $del_name ($(string.joinv (", ", param_strs.to_array ())))$del_throws;";

        if (gm.namespace_name != null && gm.namespace_name.length > 0) {
          emit_namespace_open(gm.namespace_name);
          emit_line(del_line);
          indent_level--;
          emit_line("}");
        }

        else {
          emit_line(del_line);
        }
        emit_line("");
      }


      // 1. Emit Classes
      foreach (var cls in program.classes) {
        emit_class(cls);
        emit_line("");
      }

      // 2. Emit Top-Level Helper Methods
      foreach (var gm in program.top_level_methods) {
        if (gm.is_delegate) continue;

        if (gm.namespace_name != null && gm.namespace_name.length > 0) {

          emit_namespace_open(gm.namespace_name);
          emit_method(gm, true);
          indent_level--;
          emit_line("}");
        }

        else {
          emit_method(gm, true);
        }
        emit_line("");
      }

      foreach (var il in program.top_level_inline_vala) {
        Ruby2Vala.debug(Ruby2Vala.debug_level(), "R2V", @"INLINE: $il\n");
        emit_line(il);
      }

   // 3. Emit R2VMain wrapper when entry file has top-level executable statements
   if (program.is_entry_file && program.main_stmts.size > 0) {
     var saved_sb = sb;
     sb = new StringBuilder();

     emit_line("public class R2VMain : GLib.Object {");
     indent_level++;
     emit_line("public static R2VMain instance;");

     if (symtab.classes.has_key("R2VMain")) {
       foreach (var field in symtab.classes["R2VMain"].decl.fields) {
         var ft = field.rb_type.to_vala_type();
         emit_line(@"public $ft $(field.name);");
       }
     }
     emit_line("");
     emit_line("public int run (string[] args) {");
     indent_level++;
     emit_line("RubyRuntime.init(args);");
     emit_line("try {");
     indent_level++;

     in_r2v_main_run = true;
     emit_stmt_list(program.main_stmts);
     in_r2v_main_run = false;

     indent_level--;
     emit_line("} catch (GLib.Error _err) {");
     indent_level++;
     emit_line("stderr.printf (\"%s: %s\\n\", RubyRuntime._program_ ?? \"ruby2vala\", _err.message);");
     emit_line("return 1;");
     indent_level--;
     emit_line("}");
     emit_line("RubyRuntime.run_at_exit ();");
     emit_line("return 0;");
     indent_level--;
     emit_line("}");
     emit_line("");
     emit_line("public static int main (string[] args) {");
     indent_level++;
     emit_line("instance = new R2VMain ();");
     emit_line("return instance.run (args);");
     indent_level--;
     emit_line("}");

     indent_level--;
     emit_line("}");

     var main_str = sb.str;
     sb = saved_sb;

     foreach (var def in extra_top_level_defs) {
       emit_line(def);
       emit_line("");
     }
     sb.append(main_str);
   } else {
     foreach (var def in extra_top_level_defs) {
       emit_line(def);
       emit_line("");
     }
   }




      return sb.str;
    }

private string? current_program_file = null;



    internal void emit_pre_stmt (string line) {
      pre_stmts.add(line);
    }

    internal void flush_pre_stmts () {
      if (pre_stmts.size == 0) return;
      // Copy and clear before emitting in case nested blocks flush
      var pending = new Gee.ArrayList<string> ();
      pending.add_all(pre_stmts);
      pre_stmts.clear();

      foreach (var line in pending) {
        emit_line(line);
      }
    }


    internal bool is_fundamental_instance (RbType t) {
      if (t.kind != TypeKind.CLASS || t.class_name == null) return false;
      string? cur = t.class_name;
      int depth = 0;
      while (cur != null && depth < 16) {
        if (cur == "BasicObjectInstance" || cur == "RubyRuntime.BasicObjectInstance" ||
            cur == "ObjectInstance" || cur == "RubyRuntime.ObjectInstance") {
          return true;
        }
        if (cur == "GLib.Object" || cur == "Object" ||
            cur == "RubyFullObject" || cur == "RubyRuntime.RubyFullObject") {
          return false;
        }
        Sema.ClassSymbol? csym = symtab.classes.has_key(cur) ? symtab.classes[cur] : null;
        if (csym == null && !cur.contains(".")) {
          var suffix = @".$cur";
          foreach (var cand in symtab.classes.values) {
            if (cand.decl.name.has_suffix(suffix)) {
              csym = cand;
              break;
            }
          }
        }
        if (csym == null) break;
        foreach (var iface in csym.decl.interfaces) {
          if (iface == "RubyRuntime.ObjectInstance" || iface == "ObjectInstance" ||
              iface == "RubyRuntime.BasicObjectInstance" || iface == "BasicObjectInstance") {
            return true;
          }
        }
        cur = csym.decl.super_class;
        depth++;
      }
      return false;
    }



    private void emit_class (Ir.ClassDecl cls) {
      if (cls.is_external) return;
      current_class = cls;

      bool has_ns = (cls.namespace_name != null && cls.namespace_name.length > 0);

      if (has_ns) {
        emit_namespace_open(cls.namespace_name);
      }

      // Vala's GType generator requires >= 3 characters for C type prefixes.
      // If a top-level class has NO namespace and a 1- or 2-letter name (e.g., `class IO`),
      // give it a safe `rb_<lower>_` C prefix while still generating its C struct & GType.
      if (!cls.is_external && !has_ns && cls.name.length <= 2 && !cls.name.contains(".")) {
        var lower = cls.name.down();
        emit_line(@"[CCode (lower_case_cprefix = \"rb_$(lower)_\")]");
      }

      string gen_suffix = cls.generic_params.size > 0
                    ? @"<$(string.joinv (", ", cls.generic_params.to_array ()))>"
                    : "";

      if (cls.is_enum) {
       emit_source_line(cls);
       emit_line(@"public enum $(cls.name) {");
       indent_level++;
       for (int ci = 0; ci < cls.constants.size; ci++) {
         var c = cls.constants.get(ci);
         bool is_last = (ci == cls.constants.size - 1);
         string suffix = is_last ? (cls.methods.size > 0 ? ";" : "") : ",";
         if (c.value != null && !(c.value is Ir.LiteralExpr && ((Ir.LiteralExpr) c.value).raw_value == "null")) {
           emit_line(@"$(c.name) = $(emit_expr (c.value))$suffix");
         } else {
           emit_line(@"$(c.name)$suffix");
         }
       }

       if (cls.methods.size > 0) {
         emit_line("");
         foreach (var m in cls.methods) {
           emit_method(m, false);
           emit_line("");
         }
       }
       indent_level--;
       emit_line("}");
       if (has_ns) {
         indent_level--;
         emit_line("}");
       }
       current_class = null;
       return;
     }



       if (cls.is_struct) {
         emit_line(@"public struct $(cls.name)$(gen_suffix) {");
       }
  
       else if (cls.is_interface) {

        var base_classes = new Gee.ArrayList<string> ();
        var ordered_ifaces = new Gee.ArrayList<string> ();
        var visited = new Gee.HashSet<string> ();

        foreach (var iface in cls.interfaces) {
          collect_prereqs_topo(iface, base_classes, ordered_ifaces, visited);
        }

        var prereqs = new Gee.ArrayList<string> ();
        prereqs.add_all(base_classes);
        prereqs.add_all(ordered_ifaces);

        string iface_header = prereqs.size > 0
                              ? @"public interface $(cls.name)$(gen_suffix) : $(string.joinv (", ", prereqs.to_array ())) {"
                              : @"public interface $(cls.name)$(gen_suffix) {";
        emit_line(iface_header);
      }
      
            else {
        var base_classes = new Gee.ArrayList<string> ();
        var ordered_ifaces = new Gee.ArrayList<string> ();
        var visited = new Gee.HashSet<string> ();

        if (cls.super_class != null) {
          base_classes.add(cls.super_class);
          add_canonical_visited(cls.super_class, visited);

          // Mark entire ancestor class & interface hierarchy as already satisfied
          string? anc = cls.super_class;
          var anc_guard = new Gee.HashSet<string> ();
          while (anc != null && !anc_guard.contains(anc)) {
            anc_guard.add(anc);
            add_canonical_visited(anc, visited);
            var asym = lookup_class_any(anc);
            if (asym == null) break;
            if (asym.decl.is_gobject) {
              add_canonical_visited("GLib.Object", visited);
            }
            foreach (var a_iface in asym.decl.interfaces) {
              add_canonical_visited(a_iface, visited);
            }
            anc = asym.decl.super_class;
          }
        }

        foreach (var iface in cls.interfaces) {
          collect_prereqs_topo(iface, base_classes, ordered_ifaces, visited);
        }

        if (base_classes.size == 0 && cls.is_gobject) {
          base_classes.add("GLib.Object");
        }

        var parents = new Gee.ArrayList<string> ();
        parents.add_all(base_classes);
        parents.add_all(ordered_ifaces);

        string header = parents.size > 0
                        ? @"public class $(cls.name)$(gen_suffix) : $(string.joinv (", ", parents.to_array ())) {"
                        : @"public class $(cls.name)$(gen_suffix) {";
        emit_line(header);
      }




      indent_level++;

      foreach (var il in cls.inline_vala_blocks) {
        emit_line(il);
      }

      var declared_fields = new Gee.HashSet<string> ();
      var custom_getters = new Gee.HashMap<string, Ir.MethodDecl> ();
      var custom_setters = new Gee.HashMap<string, Ir.MethodDecl> ();

      foreach (var m in cls.methods) {
        if (!m.is_property_accessor) continue;
        var base_p = m.name.has_suffix("=") ? m.name.substring(0, m.name.length - 1) : m.name;
        if (m.is_setter) {
          custom_setters[base_p] = m;
        }
        else {
          custom_getters[base_p] = m;
        }
      }
      
            // Methods & Constructors
      bool has_to_s = false;
      bool has_to_string = false;

      foreach (var m in cls.methods) {
        if (m.is_property_accessor) continue;
        if (!m.is_static && m.params.size == 0) {
          if (m.name == "to_s") has_to_s = true;
          if (m.name == "to_string") has_to_string = true;
        }
     //   emit_method(m, false, cls.is_interface);
      //  emit_line("");
      }

      if (!cls.is_interface && has_to_s && !has_to_string) {
        emit_line("public string to_string () {");
        indent_level++;
        emit_line("return this.to_s ();");
        indent_level--;
        emit_line("}");
        emit_line("");
      }

     if (cls.is_struct) {
       foreach (var prop in cls.properties) {
         var t = prop.rb_type.to_vala_type();
         var pname = escape_vala_ident(prop.name);
         declared_fields.add(prop.name);
         emit_line(@"public $t $pname;");
       }
              foreach (var field in cls.fields) {
         if (declared_fields.contains(field.name)) continue;
         declared_fields.add(field.name);
         var t = field.rb_type.to_vala_type();
         var fname = escape_vala_ident(field.name);
         emit_line(@"public $t $fname;");
       }
       if (cls.properties.size > 0 || cls.fields.size > 0) emit_line("");
       bool has_ctor = false;
       foreach (var m in cls.methods) {
         if (m.is_constructor && m.name == "initialize") { has_ctor = true; break; }
       }
       if (has_ctor) {
         emit_line(@"public $(escape_vala_ident(cls.name)).empty () {}");
         emit_line("");
       }
     } else {

       // existing class/interface property emission...
     


        // Properties (attr_reader / attr_writer / attr_accessor / @property / @get / @set)
        foreach (var prop in cls.properties) {
          var t = prop.rb_type.to_vala_type();
          var backing = @"_$(prop.name)";

                  if (cls.is_interface) {
            bool is_gobject_iface = cls.interfaces.contains("GLib.Object") || cls.is_gobject;
            if (is_gobject_iface) {
              bool is_str = (prop.rb_type.kind == TypeKind.STRING);
              string get_kw = is_str ? "owned get" : "get";
              emit_line(@"public $t $(prop.name) {");
              indent_level++;
              if (prop.has_getter) {
                emit_line(@"$get_kw {");
                indent_level++;
                emit_line(@"var v = Value (typeof ($t));");
                emit_line(@"this.get_property (\"$(prop.name)\", ref v);");
                if (is_str) {
                  emit_line("return (string) v;");
                }
                else {
                  emit_line(@"return (($t) v);");
                }
                indent_level--;
                emit_line("}");
              }
              if (prop.has_setter) {
                emit_line("set {");
                indent_level++;
                emit_line(@"var v = Value (typeof ($t));");
                if (is_str) {
                  emit_line("v.set_string (value);");
                }
                else {
                  emit_line("v = value;");
                }
                emit_line(@"this.set_property (\"$(prop.name)\", v);");
                indent_level--;
                emit_line("}");
              }
              indent_level--;
              emit_line("}");
            }
            else {
              string acc = "";
              if (prop.has_getter && prop.has_setter) acc = "get; set;";
              else if (prop.has_getter) acc = "get;";
              else if (prop.has_setter) acc = "set;";
              emit_line(@"public abstract $t $(prop.name) { $acc }");
            }
            continue;
          }
        

          var g_method = custom_getters.has_key(prop.name) ? custom_getters[prop.name] : null;
          var s_method = custom_setters.has_key(prop.name) ? custom_setters[prop.name] : null;
          bool is_static_prop = (g_method != null && g_method.is_static) || (s_method != null && s_method.is_static);
          string stat_prefix = is_static_prop ? "static " : "";

          if (g_method != null || s_method != null) {
            emit_line(@"public $stat_prefix$t $(prop.name) {");
            indent_level++;

            if (g_method != null && g_method.body != null) {
              emit_line("get {");
              indent_level++;
              var prev_m = current_method;
              current_method = g_method;
              foreach (var stmt in g_method.body.statements) {
                emit_stmt(stmt);
              }
              current_method = prev_m;
              indent_level--;
              emit_line("}");
            }

            if (s_method != null && s_method.body != null) {
              emit_line("set {");
              indent_level++;
              var prev_m = current_method;
              current_method = s_method;
              if (s_method.params.size > 0 && s_method.params[0].name != "value") {
                var pname = escape_vala_ident(s_method.params[0].name);
                emit_line(@"var $pname = value;");
              }
              foreach (var stmt in s_method.body.statements) {
                emit_stmt(stmt);
              }
              current_method = prev_m;
              indent_level--;
              emit_line("}");
            }

            indent_level--;
            emit_line("}");
          }
          else if (prop.has_getter && prop.has_setter) {
            if (resolve_is_backing_field(cls, prop.name)) {
              declared_fields.add(backing);
              if (!prop.rb_type.is_nullable && (prop.rb_type.kind == TypeKind.ARRAY || prop.rb_type.kind == TypeKind.HASH)) {
                emit_line(@"protected $t $backing = new $t ();");
              }
              else {
                emit_line(@"protected $t $backing;");
              }
              emit_line(@"public $t $(prop.name) { get { return this.$backing; } set { this.$backing = value; } }");
            }
            else if (!prop.rb_type.is_nullable && (prop.rb_type.kind == TypeKind.ARRAY || prop.rb_type.kind == TypeKind.HASH)) {
              emit_line(@"public $t $(prop.name) { get; set; default = new $t (); }");
            }

            else {
              emit_line(@"public $t $(prop.name) { get; set; }");
            }
          }

          else if (prop.has_getter) {
            declared_fields.add(backing);
            emit_line(@"protected $t $backing;");
            emit_line(@"public $t $(prop.name) { get { return this.$backing; } }");
          }
          else if (prop.has_setter) {
            declared_fields.add(backing);
            emit_line(@"protected $t $backing;");
            emit_line(@"public $t $(prop.name) { set { this.$backing = value; } }");
          }
        }

     foreach (var c in cls.constants) {
       var ct = (c.explicit_type != null && c.explicit_type.kind != TypeKind.UNKNOWN)
                ? c.explicit_type.to_vala_type()
                : (c.value.inferred_type.kind != TypeKind.UNKNOWN ? c.value.inferred_type.to_vala_type() : "int64");
       var cv = emit_expr(c.value);
       emit_line(@"public const $ct $(c.name) = $cv;");
     }


        // Fields (@ivar -> protected _ivar, @@cvar -> protected static _s_cvar)
        foreach (var field in cls.fields) {
          if (declared_fields.contains(field.name)) continue;

          var raw_prop = field.name.has_prefix("_") ? field.name.substring(1) : field.name;
          if (!custom_getters.has_key(raw_prop) && !custom_setters.has_key(raw_prop) &&
              is_auto_accessor_property(cls, raw_prop)) continue;

           declared_fields.add(field.name);
           var t = field.rb_type.to_vala_type();
           var stat = field.is_static ? "static " : "";
           if (field.default_value != null) {
             emit_line(@"protected $stat$t $(field.name) = $(emit_expr (field.default_value));");
           } else {
             emit_line(@"protected $stat$t $(field.name);");
           }

        }

        if (cls.properties.size > 0 || cls.fields.size > 0)
          emit_line("");
        }

       if (cls.static_construct_block != null) {
         emit_line("static construct {");
         indent_level++;
         emit_stmt_list(cls.static_construct_block.statements);
         indent_level--;
         emit_line("}");
         emit_line("");
       }

       if (cls.class_construct_block != null) {
         emit_line("class construct {");
         indent_level++;
         emit_stmt_list(cls.class_construct_block.statements);
         indent_level--;
         emit_line("}");
         emit_line("");
       }

       if (cls.instance_construct_block != null) {
         emit_line("construct {");
         indent_level++;
         emit_stmt_list(cls.instance_construct_block.statements);
         indent_level--;
         emit_line("}");
         emit_line("");
       }


      // Methods & Constructors (disambiguate overloaded Ruby methods with `_1`, `_2`, etc.)
      var emitted_method_counts = new Gee.HashMap<string, int> ();
      foreach (var m in cls.methods) {
        if (m.is_property_accessor) continue;
        if (!m.is_constructor) {
          var base_sym = Sema.sanitize_rb_ident(m.emit_name ?? m.name);
          var key = @"$(m.is_static ? "S:" : "I:")$base_sym";
          if (emitted_method_counts.has_key(key)) {
            int idx = emitted_method_counts[key];
            emitted_method_counts[key] = idx + 1;
            m.emit_name = @"$(base_sym)_$idx";
          } else {
            emitted_method_counts[key] = 1;
          }
        }
        emit_method(m, false, cls.is_interface);
        emit_line("");
      }



            // Auto-emit Json.Serializable Array<T> property handlers if needed
      if (!cls.is_interface && cls.interfaces.contains("Json.Serializable")) {
        var array_props = new Gee.ArrayList<Ir.PropertyDecl> ();
        foreach (var prop in cls.properties) {
          if (prop.rb_type.kind == TypeKind.ARRAY && prop.rb_type.type_args.size > 0) {
            array_props.add(prop);
          }
        }

        bool has_ser = false;
        bool has_deser = false;
        foreach (var m in cls.methods) {
          if (m.name == "serialize_property") has_ser = true;
          if (m.name == "deserialize_property") has_deser = true;
        }

        if (array_props.size > 0 && !has_ser) {
          emit_line("public Json.Node serialize_property (string property_name, GLib.Value @value, GLib.ParamSpec pspec) {");
          indent_level++;
          foreach (var prop in array_props) {
            var ekind = prop.rb_type.type_args.get(0).kind;
            emit_line(@"if (property_name == \"$(prop.name)\" && this.$(prop.name) != null) {");
            indent_level++;
            emit_line("var array = new Json.Array ();");
            emit_line(@"foreach (var item in this.$(prop.name)) {");
            indent_level++;
            if (ekind == TypeKind.INT) {
              emit_line("if (item != null) array.add_int_element (item); else array.add_null_element ();");
            }
            else if (ekind == TypeKind.FLOAT) {
              emit_line("if (item != null) array.add_double_element (item); else array.add_null_element ();");
            }
            else if (ekind == TypeKind.BOOL) {
              emit_line("if (item != null) array.add_boolean_element (item); else array.add_null_element ();");
            }
            else if (ekind == TypeKind.STRING) {
              emit_line("if ((string?) item != null) array.add_string_element (item); else array.add_null_element ();");
            }
            else {
              emit_line("if (item != null) array.add_element (Json.gobject_serialize ((GLib.Object) item)); else array.add_null_element ();");
            }
            indent_level--;
            emit_line("}");
            emit_line("var node = new Json.Node (Json.NodeType.ARRAY);");
            emit_line("node.set_array (array);");
            emit_line("return node;");
            indent_level--;
            emit_line("}");
          }
          emit_line("return default_serialize_property (property_name, @value, pspec);");
          indent_level--;
          emit_line("}");
          emit_line("");
        }

        if (array_props.size > 0 && !has_deser) {
          emit_line("public bool deserialize_property (string property_name, out GLib.Value @value, GLib.ParamSpec pspec, Json.Node property_node) {");
          indent_level++;
          foreach (var prop in array_props) {
            var vtype = prop.rb_type.to_vala_type();
            var etype = prop.rb_type.type_args.get(0);
            var ekind = etype.kind;
            
            emit_line(@"if (property_name == \"$(prop.name)\" && property_node.get_node_type () == Json.NodeType.ARRAY) {");
            indent_level++;
            emit_line(@"var list = new $vtype ();");
            emit_line("foreach (unowned Json.Node el in property_node.get_array ().get_elements ()) {");
            indent_level++;
            if (ekind == TypeKind.INT) {
              emit_line("list.add (el.is_null () ? null : (int64?) el.get_int ());");
            }
            else if (ekind == TypeKind.FLOAT) {
              emit_line("list.add (el.is_null () ? null : (double?) el.get_double ());");
            }
            else if (ekind == TypeKind.BOOL) {
              emit_line("list.add (el.is_null () ? null : (bool?) el.get_boolean ());");
            }
            else if (ekind == TypeKind.STRING) {
              emit_line("list.add (el.is_null () ? null : el.get_string ());");
            }
            else {
              var ecls = etype.class_name ?? "GLib.Object";
              emit_line(@"var item = Json.gobject_deserialize (typeof ($ecls), el) as $ecls;");
              emit_line("if (item != null) list.add (item);");
            }

            indent_level--;
            emit_line("}");

            emit_line("if (@value.type () == GLib.Type.INVALID) @value.init (pspec.value_type);");
            emit_line("@value.set_object (list);");
            emit_line("return true;");

            indent_level--;
            emit_line("}");
          }
          emit_line("return default_deserialize_property (property_name, out @value, pspec, property_node);");
          indent_level--;
          emit_line("}");
          emit_line("");
        }
      }



      indent_level--;
      emit_line("}");

      if (has_ns) {
indent_level--;
emit_line("}");
}
current_class = null;
}

        private Sema.ClassSymbol? lookup_class_any (string name) {
      if (symtab.classes.has_key(name)) return symtab.classes[name];
      if (!name.contains(".")) {
        foreach (var entry in symtab.classes.entries) {
          if (entry.key.has_suffix(@".$name") || entry.value.decl.name == name) {
            return entry.value;
          }
        }
      }
      return null;
    }

    private void add_canonical_visited (string name, Gee.HashSet<string> visited) {
      visited.add(name);
      var csym = lookup_class_any(name);
      if (csym != null) {
        visited.add(csym.decl.name);
        if (csym.decl.namespace_name != null && csym.decl.namespace_name.length > 0) {
          var qname = csym.decl.name.contains(".")
                      ? csym.decl.name
                      : @"$(csym.decl.namespace_name).$(csym.decl.name)";
          visited.add(qname);
        }
      }
    }

    private bool class_derives_from (string sub_name, string base_name) {
      var sub_vis = new Gee.HashSet<string> ();
      string? cur = sub_name;
      while (cur != null && !sub_vis.contains(cur)) {
        add_canonical_visited(cur, sub_vis);
        if (sub_vis.contains(base_name)) return true;
        var bsym = lookup_class_any(base_name);
        if (bsym != null && sub_vis.contains(bsym.decl.name)) return true;
        var csym = lookup_class_any(cur);
        if (csym == null) break;
        if (csym.decl.is_gobject && (base_name == "GLib.Object" || base_name == "Object")) return true;
        cur = csym.decl.super_class;
      }
      return false;
    }

    private void collect_prereqs_topo (
      string iface_name,
      Gee.ArrayList<string> base_classes,
      Gee.ArrayList<string> ordered_ifaces,
      Gee.HashSet<string> visited
    ) {
      if (visited.contains(iface_name)) return;
      var csym = lookup_class_any(iface_name);
      if (csym != null && visited.contains(csym.decl.name)) return;
      add_canonical_visited(iface_name, visited);

      bool is_class = (iface_name == "GLib.Object") ||
                      (csym != null && !csym.is_interface && !csym.is_struct && !csym.is_enum);

      if (is_class) {
        if (base_classes.size == 0) {
          base_classes.add(iface_name);
        } else {
          var existing = base_classes.get(0);
          if (class_derives_from(existing, iface_name)) {
            // Existing superclass or prerequisite already satisfies `iface_name`
            return;
          }
          if (class_derives_from(iface_name, existing)) {
            // `iface_name` is more derived than `existing`; promote `base_classes[0]`
            base_classes.set(0, iface_name);
            return;
          }
          if (!base_classes.contains(iface_name)) {
            base_classes.add(iface_name);
          }
        }
        return;
      }

      // Depth-first: visit this interface's prerequisites BEFORE adding this interface
      if (csym != null) {
        foreach (var prereq in csym.decl.interfaces) {
          collect_prereqs_topo(prereq, base_classes, ordered_ifaces, visited);
        }
      }

      if (!ordered_ifaces.contains(iface_name)) {
        ordered_ifaces.add(iface_name);
      }
    }



    private bool is_non_gobject_type_instance (RbType t) {
      if (t.kind != TypeKind.CLASS || t.class_name == null) return false;
      var cname = t.class_name;
      int lt = cname.index_of("<");
      if (lt > 0) cname = cname.substring(0, lt);

      if (!symtab.classes.has_key(cname)) return false;
      var csym = symtab.classes[cname];
      if (csym.is_struct || csym.is_enum || csym.is_interface || csym.decl.is_external) return false;

      // Walk superclass chain to see if it derives from GLib.Object
      var cur = csym;
      var visited = new Gee.HashSet<string> ();
      while (cur != null && !visited.contains(cur.decl.name)) {
        visited.add(cur.decl.name);
        if (cur.decl.is_gobject || cur.decl.super_class == "GLib.Object" || cur.decl.interfaces.size > 0) {
          return false;
        }
        if (cur.decl.super_class != null && symtab.classes.has_key(cur.decl.super_class)) {
          cur = symtab.classes[cur.decl.super_class];
        }
        else {
          break;
        }
      }
      return true;
    }


    internal bool has_property(Ir.ClassDecl cls, string name) {
      foreach (var p in cls.properties) {
        if (p.name == name)
          return true;
      }
      return false;
    }

    internal Ir.MethodDecl? current_method = null;

    internal static string to_gee_elem_type (RbType t) {
      var v = t.to_vala_type();

      if (v == "int64" || v == "double" || v == "bool") return @"$v?";
      return v;
    }

    internal void emit_method (Ir.MethodDecl m, bool is_static_context, bool is_interface = false) {
      emit_source_line(m);
      if (m.is_external || m.is_delegate) return;
      var prev_prog_file = current_program_file;
      if (m.source_file != null && m.source_file.length > 0) {
        current_program_file = m.source_file;
      }

      var prev_method = current_method;
      current_method = m;

      // 1. Visibility & Modifiers
      string vis = "public ";
      string mods = "";

      if (m.is_signal) {
        if (!is_interface && m.body != null && m.body.statements.size > 0) {
          mods = "virtual signal ";
        }
        else {
          mods = "signal ";
        }
      }
      else if (is_static_context || m.is_static) {
        mods = "static ";
      }
      else if (!m.is_constructor) {
        if (m.is_override) {
          mods = "override ";
        }
        else if (m.is_abstract) {
          mods = "abstract ";
        }
        else if (m.is_new_slot) {
          mods = "new ";
        }
        else if (m.is_virtual) {
          mods = "virtual ";
        }
      }

      string async_kw = (!m.is_constructor && m.is_async) ? "async " : "";

      // 2. Method Name & Return Type
      string mname = Sema.sanitize_rb_ident(m.emit_name ?? m.name);
      string ret_str = "";

   if (m.is_constructor) {
     if (current_class != null && m.emit_name != null && m.emit_name.length > 0 && m.emit_name != "initialize") {
       mname = @"$(current_class.name).$(Sema.sanitize_rb_ident (m.emit_name))";
     } else {
       mname = current_class != null ? current_class.name : mname;
     }
   }


      else {
        ret_str = m.return_type.to_vala_type() + " ";
      }

      // 3. Parameters
      var param_strs = new Gee.ArrayList<string> ();
      var deferred_param_stmts = new Gee.ArrayList<string> ();

      foreach (var p in m.params) {
        string ptype = p.rb_type.to_vala_type();
        string pname = escape_vala_ident(p.name);
        string pdef = "";

        if (p.default_value != null) {
          int pre_before = pre_stmts.size;
          var def_code = emit_expr(p.default_value);
          if (pre_stmts.size > pre_before) {
            var drained = new Gee.ArrayList<string> ();
            while (pre_stmts.size > pre_before) {
              drained.insert(0, pre_stmts.remove_at(pre_stmts.size - 1));
            }
            if (!ptype.has_suffix("?") && ptype != "RbValue") {
              ptype += "?";
            }
            string raw_pname = @"_arg_$(p.name)";
            pdef = " = null";
            deferred_param_stmts.add(@"var $pname = $raw_pname;");
            deferred_param_stmts.add(@"if ($pname == null) {");
            foreach (var dline in drained) {
              deferred_param_stmts.add(@"    $dline");
            }
            deferred_param_stmts.add(@"    $pname = $def_code;");
            deferred_param_stmts.add("}");
            pname = raw_pname;

          } else {
            pdef = @" = $def_code";
          }
        }
        var dir = "";
        dir = @"$(p.direction)";
        param_strs.add(@"$dir$ptype $pname$pdef");
      }

      string params_joined = string.joinv(", ", param_strs.to_array());
      string throws_clause = "";
      if (m.throws_types.size > 0) {
        throws_clause = @" throws $(string.joinv (", ", m.throws_types.to_array ()))";
      } else if (m.can_throw) {
        throws_clause = " throws GLib.Error";
      }

      string m_gen_suffix = (!m.is_constructor && m.generic_params.size > 0)
                      ? @"<$(string.joinv (", ", m.generic_params.to_array ()))>"
                      : "";

      // 4. Abstract / Signal / Bodyless Interface Signature vs Body
      bool has_body = (m.body != null && m.body.statements.size > 0);
      if ((is_interface && !has_body) || m.is_abstract || (m.is_signal && !has_body)) {
        emit_line(@"$vis$mods$async_kw$ret_str$mname ($params_joined)$throws_clause;");
        current_method = prev_method;
        return;
      }

      if (mname.has_suffix("=")) {
        mname = @"set_$(mname.substring (0, mname.length - 1))";
      }

      emit_line(@"$vis$mods$async_kw$ret_str$mname$(m_gen_suffix) ($params_joined)$throws_clause {");
      indent_level++;
      last_hoisted_try_ret_var = null;

      foreach (var dstmt in deferred_param_stmts) {
        emit_line(dstmt);
      }

      if (m.body != null) {
        emit_stmt_list(m.body.statements);
      }


      if (!m.is_constructor && m.return_type.kind != TypeKind.VOID && last_hoisted_try_ret_var != null) {
        emit_line(@"return $last_hoisted_try_ret_var;");
      }

      indent_level--;
      emit_line("}");
      emit_line("");

      current_method = prev_method;
    }


    private void emit_case_stmt (Ir.CaseStmt cs) {
      string? subj_var = null;

      if (cs.subject != null) {
        var subj_code = emit_expr(cs.subject);
        subj_var = @"_case_$(temp_counter++)";
        emit_pre_stmt(@"var $subj_var = $subj_code;");
      }
      flush_pre_stmts();

      for (int i = 0; i < cs.branches.size; i++) {
        var br = cs.branches.get(i);
        var cond_sb = new StringBuilder();

        for (int j = 0; j < br.matches.size; j++) {
          if (j > 0) cond_sb.append(" || ");
          var m = br.matches.get(j);

          if (subj_var != null) {
            cond_sb.append(@"($subj_var == $(emit_expr (m)))");
          }
          else {
            cond_sb.append(emit_truthy_condition(m));
          }
        }
        var keyword = (i == 0) ? "if" : "} else if";
        emit_line(@"$keyword ($cond_sb) {");
        indent_level++;

        emit_stmt_list(br.body.statements);
        indent_level--;
      }

      if (cs.else_block != null) {
        emit_line("} else {");
        indent_level++;

        emit_stmt_list(cs.else_block.statements);
        indent_level--;
      }

      if (cs.branches.size > 0) emit_line("}");
    }

    private bool try_extract_await_stmt (Ir.Stmt stmt, out Ir.AwaitExpr? aw_out, out Ir.AssignStmt? assign_out) {
      aw_out = null;
      assign_out = null;

      if (stmt is Ir.ExprStmt) {
        var es = (Ir.ExprStmt) stmt;
        if (es.expr is Ir.AwaitExpr) {
          aw_out = (Ir.AwaitExpr) es.expr;
          return true;
        }
      } else if (stmt is Ir.AssignStmt) {
        var a = (Ir.AssignStmt) stmt;
        if (a.value is Ir.AwaitExpr) {
          aw_out = (Ir.AwaitExpr) a.value;
          assign_out = a;
          return true;
        }
      }
      return false;
    }

    private void emit_await_continuation (Ir.AwaitExpr aw, Ir.AssignStmt? assign, Gee.List<Ir.Stmt> remaining_stmts) {
      string prefix = "";
      string args_str = "";

      if (aw.target is Ir.CallExpr) {
        var call = (Ir.CallExpr) aw.target;
        if (call.receiver is Ir.MethodRefExpr) {
          prefix = emit_expr_unwrapped(call.receiver);
          args_str = emit_call_arg_list(call);
        } else if (call.receiver != null) {
          var rcode = emit_expr(call.receiver);
          prefix = @"$rcode.$(call.sane_method_name)";
          args_str = emit_call_arg_list(call);
        } else {
          prefix = call.sane_method_name;
          args_str = emit_call_arg_list(call);
        }
      } else {
        prefix = emit_expr_unwrapped(aw.target);
      }

      flush_pre_stmts();

      string res_var = @"_res_$(temp_counter++)";
      string sep = (args_str.length > 0) ? ", " : "";
      emit_line(@"$prefix.begin ($args_str$sep(_obj, $res_var) => {");
      indent_level++;
      emit_line("try {");
      indent_level++;

      if (assign != null) {
        if (assign.target_kind == Ir.AssignTargetKind.LOCAL) {
          var target_name = escape_vala_ident(assign.target_name);
          if (assign.is_first_declaration) {
            var decl_type = (assign.explicit_type != null)
                            ? assign.explicit_type.to_vala_type()
                            : (aw.inferred_type.kind != TypeKind.UNKNOWN && aw.inferred_type.kind != TypeKind.VOID
                               ? aw.inferred_type.to_vala_type()
                               : "var");
            emit_line(@"$decl_type $target_name = $prefix.end ($res_var);");
          } else {
            emit_line(@"$target_name = $prefix.end ($res_var);");
          }
        } else {
          var target = escape_vala_ident(format_target_var(assign.target_kind, assign.target_name));
          emit_line(@"$target = $prefix.end ($res_var);");
        }
      } else {
        emit_line(@"$prefix.end ($res_var);");
      }

      // Emit the rest of the enclosing block inside the continuation callback
      emit_stmt_list(remaining_stmts);

      indent_level--;
      emit_line("} catch (GLib.Error _err) {");
      indent_level++;
      emit_line("stderr.printf (\"%s: %s\\n\", RubyRuntime._program_ ?? \"ruby2vala\", _err.message);");
      indent_level--;
      emit_line("}");
      indent_level--;
      emit_line("});");
    }

    internal void emit_stmt_list (Gee.List<Ir.Stmt> stmts) {
      for (int i = 0; i < stmts.size; i++) {
        Ir.AwaitExpr? aw = null;
        Ir.AssignStmt? assign = null;

        if (try_extract_await_stmt(stmts.get(i), out aw, out assign) && aw != null) {
          var rest = new Gee.ArrayList<Ir.Stmt> ();
          for (int j = i + 1; j < stmts.size; j++) {
            rest.add(stmts.get(j));
          }
          emit_await_continuation(aw, assign, rest);
          break;
        }

        emit_stmt(stmts.get(i));
      }
    }

    internal Gee.ArrayList<string> extra_top_level_defs = new Gee.ArrayList<string> ();

    internal void emit_stmt (Ir.Stmt stmt) {
      emit_source_line(stmt);
      last_hoisted_try_ret_var = null;


      if (stmt is Ir.ForStmt) {
        var f = (Ir.ForStmt) stmt;
        var fn=f.var_name;

        if (f.collection is Ir.RangeExpr) {
          var r = (Ir.RangeExpr) f.collection;
          var start_code = emit_expr(r.start_expr);
          var end_code = emit_expr(r.end_expr);
          string op = r.is_exclusive ? "<" : "<=";
          flush_pre_stmts();
          emit_line(@"for (int64 $(fn) = $start_code; $(f.var_name) $op $end_code; $(f.var_name)++) {");
        }
        else {
          var col_code = emit_expr(f.collection);
          flush_pre_stmts();
          string vtype = (f.elem_type.kind == TypeKind.INT && !f.elem_type.is_nullable) ? "int64" : "var";

          //string vtype = (f.elem_type.kind == TypeKind.INT) ? "int64" : "var";
          emit_line(@"foreach ($vtype $(fn) in $col_code) {");

        }
        indent_level++;

        emit_stmt_list(f.body.statements);
        indent_level--;
        emit_line("}");
        return;
      }

// Exception stuff
      if (stmt is Ir.RaiseStmt) {
        var rs = (Ir.RaiseStmt) stmt;
        string domain = rs.error_domain ?? "RubyError.RUNTIME";
        string msg = rs.message_expr != null ? emit_expr (rs.message_expr) : "\"RuntimeError\"";

        flush_pre_stmts();
        emit_line(@"throw new $domain (\"%s\", $msg);");
        return;
      }

      if (stmt is Ir.RetryStmt) {
        emit_line("continue;");
        return;
      }

      // begin BEGIN ugh
            if (stmt is Ir.BeginRescueStmt) {
        var br = (Ir.BeginRescueStmt) stmt;

        bool has_ensure = (br.ensure_block != null);
        bool hoist_ret = (has_ensure && current_method != null &&
                          current_method.return_type.kind != TypeKind.VOID &&
                          begin_rescue_has_return(br));

        var prev_try_ret = active_try_ret_var;
        var prev_try_has_ret = active_try_has_ret_var;

        string? ret_var = null;
        string? has_ret_var = null;
        string? ensure_err_var = null;

        if (hoist_ret) {
          int id = temp_counter++;
          ret_var = @"_try_ret_$id";
          has_ret_var = @"_has_try_ret_$id";
          var rt = current_method.return_type;
          string vtype = rt.to_vala_type();
          string def_val = (rt.kind == TypeKind.INT || rt.kind == TypeKind.FLOAT) ? "0"
                           : (rt.kind == TypeKind.BOOL ? "false" : "null");

          emit_line(@"$vtype $ret_var = $def_val;");
          emit_line(@"bool $has_ret_var = false;");

          active_try_ret_var = ret_var;
          active_try_has_ret_var = has_ret_var;
        }

        if (has_ensure) {
          ensure_err_var = @"_ensure_err_$(temp_counter++)";
          emit_line(@"GLib.Error? $ensure_err_var = null;");
        }

        // Hoist locals first declared inside `begin` / `rescue` so they remain visible after `end`
        var hoisted_try_locals = new Gee.HashSet<string> ();
        hoist_locals_in_block(br.try_block, hoisted_try_locals);
        foreach (var rc in br.rescues) {
          hoist_locals_in_block(rc.body, hoisted_try_locals);
        }

        
        if (br.has_retry) {
          emit_line("while (true) {");
          indent_level++;
        }

        emit_line("try {");
        indent_level++;
        bool seen_try_ret = false;

        foreach (var s in br.try_block.statements) {
          if (hoist_ret && seen_try_ret) {
            emit_line(@"if (!$has_ret_var) {");
            indent_level++;
            emit_stmt(s);
            indent_level--;
            emit_line("}");
          }
          else {
            emit_stmt(s);
          }

          if (hoist_ret && stmt_may_return(s))  seen_try_ret = true;
        }

        if (br.has_retry) {
          emit_line("break;");
        }
        indent_level--;

        bool has_catch_all = false;

        foreach (var rc in br.rescues) {
          string vname = rc.var_name ?? @"_err_$(temp_counter++)";

          if (rc.exception_types.size == 0) {
            has_catch_all = true;
            emit_line(@"} catch (GLib.Error $vname) {");
            indent_level++;
            bool seen_catch_ret = false;

            foreach (var s in rc.body.statements) {
              if (hoist_ret && seen_catch_ret) {
                emit_line(@"if (!$has_ret_var) {");
                indent_level++;
                emit_stmt(s);
                indent_level--;
                emit_line("}");
              }
              else {
                emit_stmt(s);
              }

              if (hoist_ret && stmt_may_return(s))  seen_catch_ret = true;
            }
            indent_level--;
          }
          else {
            foreach (var exc in rc.exception_types) {
              if (exc.length == 0 || exc == "StandardError" || exc == "RuntimeError" || exc == "Exception") {
                has_catch_all = true;
              }
              string catch_type = (exc.length == 0 || exc == "StandardError" || exc == "RuntimeError" || exc == "Exception")
                                  ? "GLib.Error"
                                  : exc;
              emit_line(@"} catch ($catch_type $vname) {");

              indent_level++;
              bool seen_catch_ret = false;

              foreach (var s in rc.body.statements) {
                if (hoist_ret && seen_catch_ret) {
                  emit_line(@"if (!$has_ret_var) {");
                  indent_level++;
                  emit_stmt(s);
                  indent_level--;
                  emit_line("}");
                }
                else {
                  emit_stmt(s);
                }

                if (hoist_ret && stmt_may_return(s))  seen_catch_ret = true;
              }
              indent_level--;
            }
          }
        }

        // Capture any uncaught GLib.Error so `ensure_block` runs before rethrowing
        if (has_ensure && !has_catch_all) {
          string uncaught_v = @"_uncaught_$(temp_counter++)";
          emit_line(@"} catch (GLib.Error $uncaught_v) {");
          indent_level++;
          emit_line(@"$ensure_err_var = $uncaught_v;");
          indent_level--;
        }

        emit_line("}");

        if (br.has_retry) {
          indent_level--;
          emit_line("}");
        }

        // Restore outer try-return context before emitting `ensure_block`
        active_try_ret_var = prev_try_ret;
        active_try_has_ret_var = prev_try_has_ret;

        if (has_ensure) {
          foreach (var s in br.ensure_block.statements) {
            emit_stmt(s);
          }
          emit_line(@"if ($ensure_err_var != null) {");
          indent_level++;
          emit_line(@"throw $ensure_err_var;");
          indent_level--;
          emit_line("}");
        }

        if (hoist_ret && ret_var != null && has_ret_var != null) {
          emit_line(@"if ($has_ret_var) {");
          indent_level++;
          emit_line(@"return $ret_var;");
          indent_level--;
          emit_line("}");
          last_hoisted_try_ret_var = ret_var;
        }
        return;
      }


      // endbegin


      if (stmt is Ir.AssignStmt) {
        var a = (Ir.AssignStmt) stmt;

        bool predeclared_self_ref = false;
        if (a.target_kind == Ir.AssignTargetKind.LOCAL && a.is_first_declaration &&
            a.value is Ir.CallExpr && a.value.inferred_type.kind == TypeKind.CLASS) {
          var ce = (Ir.CallExpr) a.value;
          bool has_closure = (ce.iterator_block != null);
          foreach (var arg in ce.args) {
            if (arg is Ir.LambdaExpr) has_closure = true;
          }
          if (has_closure) {
            var target_name = escape_vala_ident(a.target_name);
            var decl_type = (a.explicit_type ?? a.value.inferred_type).to_vala_type();
            emit_line(@"$decl_type $(target_name) = null;");
            predeclared_self_ref = true;
          }
        }

        var val_code = emit_expr(a.value);
        flush_pre_stmts();

        if (a.target_kind == Ir.AssignTargetKind.LOCAL) {
          var target_name = escape_vala_ident(a.target_name);
          if (a.is_first_declaration && !predeclared_self_ref) {
            var decl_type = a.explicit_type != null
                         ? a.explicit_type.to_vala_type ()
                         : ((a.value.inferred_type.kind == TypeKind.INT || a.value.inferred_type.kind == TypeKind.DELEGATE)
                            ? a.value.inferred_type.to_vala_type ()
                            : "var");

            emit_line(@"$decl_type $(target_name) = $val_code;");
          }

          else {
            emit_line(@"$(target_name) = $val_code;");
          }
        }
        else {
          var target = format_target_var(a.target_kind, a.target_name);
          target = escape_vala_ident(target);
          emit_line(@"$target = $val_code;");
        }
      }

      else if (stmt is Ir.InlineValaStmt) {
        foreach (var line in ((Ir.InlineValaStmt) stmt).raw_vala.split("\n")) {
          emit_line(line);
        }
      }
      else if (stmt is Ir.WhileStmt) {
        var ws = (Ir.WhileStmt) stmt;
        var cond_code = emit_truthy_condition(ws.condition);
        flush_pre_stmts();
        emit_line(@"while ($cond_code) {");
        indent_level++;

        emit_stmt_list(ws.body.statements);
        indent_level--;
        emit_line("}");
      }

      else if (stmt is Ir.CaseStmt) {
        emit_case_stmt((Ir.CaseStmt) stmt);

      }
      else if (stmt is Ir.ReturnStmt) {
        var ret = (Ir.ReturnStmt) stmt;

        if (active_try_ret_var != null) {
          if (ret.value != null) {
            var val_code = emit_expr(ret.value);
            flush_pre_stmts();
            emit_line(@"$active_try_ret_var = $val_code;");
          }
          emit_line(@"$active_try_has_ret_var = true;");
        }
        else if (ret.value != null) {
          var val_code = emit_expr(ret.value);
          flush_pre_stmts();
          emit_line(@"return $val_code;");
        }
        else {
          emit_line("return;");
        }
      }
      else if (stmt is Ir.IfStmt) {
        var ifs = (Ir.IfStmt) stmt;
        var cond_code = emit_truthy_condition(ifs.condition);
        flush_pre_stmts();
        emit_line(@"if ($cond_code) {");
        indent_level++;

        emit_stmt_list(ifs.then_block.statements);
        indent_level--;

        if (ifs.else_block != null) {
          emit_line("} else {");
          indent_level++;

          emit_stmt_list(ifs.else_block.statements);
          indent_level--;
        }
        emit_line("}");
      }
      else if (stmt is Ir.NextStmt) {
        var nxt = (Ir.NextStmt) stmt;

        if (active_map_out_var != null) {
          // Inside `.map { |x| next val if cond; ... }`
          var val_code = nxt.value != null ? emit_expr (nxt.value) : "null";

          flush_pre_stmts();
          emit_line(active_map_is_vala_array
                    ? @"$active_map_out_var += $val_code;"
                    : @"$active_map_out_var.add ($val_code);");
          emit_line("continue;");
        }
        else if (active_select_out_var != null) {
          // Inside `.select { |x| next true if cond; ... }`
          if (nxt.value != null) {
            var cond_code = emit_truthy_condition(nxt.value);
            flush_pre_stmts();
            emit_line(@"if ($cond_code) {");
            indent_level++;
            emit_line(active_select_is_vala_array
                      ? @"$active_select_out_var += $active_select_item_var;"
                      : @"$active_select_out_var.add ($active_select_item_var);");
            indent_level--;
            emit_line("}");
          }
          emit_line("continue;");
        }
        else if (in_closure_body) {
          // Inside a Vala closure `(x) => { ... }`
          if (nxt.value != null) {
            var val_code = emit_expr(nxt.value);
            if (closure_return_type != null && closure_return_type.kind != TypeKind.VOID &&
                closure_return_type.kind != TypeKind.UNKNOWN && nxt.value.cast_to == null) {
              val_code = apply_cast(val_code, nxt.value.inferred_type, closure_return_type);
            }
            flush_pre_stmts();
            emit_line(@"return $val_code;");
          }
          else if (closure_return_type != null && closure_return_type.kind != TypeKind.VOID) {
            emit_line("return null;");
          }
          else {
            emit_line("return;");
          }
        }
        else {
          // Standard `while`, `for`, `each`, `times` loop
          emit_line("continue;");
        }
        return;
      }
      else if (stmt is Ir.BreakStmt) {
        var brk = (Ir.BreakStmt) stmt;

        if (brk.value != null && active_loop_break_var != null) {
          var val_code = emit_expr(brk.value);
          flush_pre_stmts();
          emit_line(@"$active_loop_break_var = $val_code;");
        }
        emit_line("break;");
        return;
      }
      else if (stmt is Ir.ExprStmt) {
        var es = (Ir.ExprStmt) stmt;

        bool is_compound_or_or_assign = (es.expr is Ir.CompoundAssignExpr) || (es.expr is Ir.OrAssignExpr);

        bool is_array_append = (es.expr is Ir.CallExpr) &&
                            ((Ir.CallExpr) es.expr).method_name == "<<" &&
                            ((Ir.CallExpr) es.expr).receiver != null &&
                            (((Ir.CallExpr) es.expr).receiver.inferred_type.kind == TypeKind.ARRAY ||
                             (((Ir.CallExpr) es.expr).receiver.inferred_type.kind == TypeKind.STRING &&
                              ((Ir.CallExpr) es.expr).receiver is Ir.VarRefExpr));


        bool is_prop_setter = (es.expr is Ir.CallExpr) &&
                              ((Ir.CallExpr) es.expr).method_name != "[]=" &&
                              ((Ir.CallExpr) es.expr).method_name.has_suffix("=") &&
                              ((Ir.CallExpr) es.expr).method_name != "==" &&
                              ((Ir.CallExpr) es.expr).method_name != "!=" &&
                              ((Ir.CallExpr) es.expr).method_name != "<=" &&
                              ((Ir.CallExpr) es.expr).method_name != ">=" &&
                              ((Ir.CallExpr) es.expr).args.size >= 1;

        bool is_pre_stmt_index_setter = false;
        if (es.expr is Ir.CallExpr && ((Ir.CallExpr) es.expr).method_name == "[]=") {
          var icall = (Ir.CallExpr) es.expr;
          var rkind = (icall.receiver != null) ? icall.receiver.inferred_type.kind : TypeKind.UNKNOWN;
          bool is_env = (icall.receiver is Ir.VarRefExpr && ((Ir.VarRefExpr) icall.receiver).name == "ENV");

          if (rkind == TypeKind.ARRAY || rkind == TypeKind.VALA_ARRAY || is_env) {
            is_pre_stmt_index_setter = true;
          }
        }

        var code = emit_expr(es.expr);
        flush_pre_stmts();
        if (is_compound_or_or_assign || is_array_append || is_prop_setter || is_pre_stmt_index_setter) {
          // Statement already emitted via pre_stmts.
          if (es.is_implicit_return && !in_closure_body && !in_r2v_main_run &&
              current_method != null && current_method.return_type.kind != TypeKind.VOID) {
            emit_line(@"return $code;");
          }
        }





     else if (es.is_implicit_return) {
       if (in_closure_body && closure_return_type != null &&
           closure_return_type.kind != TypeKind.VOID && closure_return_type.kind != TypeKind.UNKNOWN &&
           es.expr.cast_to == null) {
         code = apply_cast(code, effective_from_type(es.expr, closure_return_type, code), closure_return_type);
       }
       emit_line(@"return $code;");
     }



        else {
          emit_line(@"$code;");
        }


      }


    }

    private bool stmt_may_return (Ir.Stmt s) {
      if (s is Ir.ReturnStmt) return true;

      if (s is Ir.ExprStmt && ((Ir.ExprStmt) s).is_implicit_return) return true;

      if (s is Ir.IfStmt) {
        var ifs = (Ir.IfStmt) s;
        return block_contains_return(ifs.then_block) || block_contains_return(ifs.else_block);
      }

      if (s is Ir.CaseStmt) {
        var cs = (Ir.CaseStmt) s;

        foreach (var br in cs.branches) {
          if (block_contains_return(br.body))  return true;
        }
        return block_contains_return(cs.else_block);
      }
      return false;
    }

    private bool block_contains_return (Ir.Block? block) {
      if (block == null) return false;

      foreach (var s in block.statements) {
        if (stmt_may_return(s))  return true;
      }
      return false;
    }

    private string emit_or_assign (Ir.OrAssignExpr oa) {
      var target = format_target_var(oa.target_kind, oa.target_name);
      var rhs = emit_expr(oa.value);

      if (oa.inferred_type.kind == TypeKind.DYNAMIC) {
        emit_pre_stmt(@"if (!RbValue.is_truthy ($target)) $target = $rhs;");
      }
      else {
        emit_pre_stmt(@"$target = $target ?? $rhs;");
      }
      return target;
    }

    private string emit_truthy_condition (Ir.Expr cond) {
      return emit_as_bool(cond);
    }

    private string emit_as_bool (Ir.Expr expr) {
      var code = emit_expr(expr);
      var t = expr.inferred_type;

      if (t.kind == TypeKind.BOOL || (t.kind == TypeKind.CLASS && t.class_name == "bool")) {
        return t.is_nullable ? @"($code ?? false)" : code;
      }

      if (t.kind == TypeKind.NIL) {
        return "false";
      }

      if (t.kind == TypeKind.DYNAMIC || t.kind == TypeKind.UNKNOWN) {
        return @"RbValue.is_truthy ($code)";
      }

      if (t.kind == TypeKind.INT || t.kind == TypeKind.FLOAT || Sema.TypeAnalyzer.is_c_scalar_class(t)) {
        return t.is_nullable ? @"($code != null)" : "true";
      }


      // String, Class, Array, Hash, Regex, Delegate (nullable or non-nullable)
      return @"($code != null)";
    }


    internal string emit_expr(Ir.Expr expr) {
      string raw_code = emit_expr_unwrapped(expr);

      if (raw_code == "ARGV") raw_code = "RubyRuntime._argv_";

      if (expr is Ir.GlobalRefExpr) {
        var gvar = ((Ir.GlobalRefExpr)expr).name;
       // stderr.printf("gvar: %s\n",gvar);
        if (((Ir.GlobalRefExpr)expr).name == "$0") raw_code = "RubyRuntime._program_";
      }

      if (expr.cast_to != null) {
        var target_t = expr.cast_to.to_vala_type();
        if (target_t == "void") {
          var loc = (expr.line > 0) ? @"line $(expr.line)" : "unknown line";
          GLib.error(@"Compile error ($loc): invalid cast of `$(raw_code)` to `void`");
        }
        var from_t = expr.inferred_type;
        if (expr.cast_to.kind == TypeKind.DYNAMIC && from_t.kind == TypeKind.DYNAMIC) {
          if (expr is Ir.ArrayExpr) {
            from_t = new RbType(TypeKind.ARRAY);
          } else if (expr is Ir.HashExpr) {
            from_t = new RbType(TypeKind.HASH);
          } else if (expr is Ir.CallExpr && ((Ir.CallExpr) expr).method_name == "new" &&
                     ((Ir.CallExpr) expr).receiver != null) {
            var r_name = emit_expr_unwrapped(((Ir.CallExpr) expr).receiver);
            from_t = new RbType(TypeKind.CLASS, r_name);
          }
        }
             return apply_cast(raw_code, effective_from_type(expr, expr.cast_to, raw_code), expr.cast_to);

      }

      return raw_code;
    }
    
    private RbType effective_from_type (Ir.Expr expr, RbType to, string? raw_code = null) {
      var from_t = expr.inferred_type;
      if (to.kind == TypeKind.DYNAMIC && (from_t.kind == TypeKind.DYNAMIC || from_t.kind == TypeKind.UNKNOWN)) {
        if (expr is Ir.ArrayExpr) {
          return new RbType(TypeKind.ARRAY);
        }
        if (expr is Ir.HashExpr) {
          return new RbType(TypeKind.HASH);
        }
        if (raw_code != null && raw_code.has_prefix("new ")) {
          int paren = raw_code.index_of(" (", 4);
          if (paren > 4) {
            var cls_name = raw_code.substring(4, paren - 4).strip();
            if (!cls_name.has_prefix("RbValue")) {
              return new RbType(TypeKind.CLASS, cls_name);
            }
          }
        }
      }
      return from_t;
    }



    private Ir.MethodDecl? find_delegate (string name) {
      if (symtab.delegates.has_key(name)) return symtab.delegates[name];
      int dot = name.last_index_of(".");
      if (dot >= 0) {
        var short_name = name.substring(dot + 1);
        if (symtab.delegates.has_key(short_name)) return symtab.delegates[short_name];
      } else {
        var suffix = @".$name";
        foreach (var cand in symtab.delegates.values) {
          if (cand.name.has_suffix(suffix) || (cand.delegate_type_name != null && cand.delegate_type_name.has_suffix(suffix))) {
            return cand;
          }
        }
      }
      return null;
    }

    internal string render_closure_body (string param_str, Ir.Block body, Gee.List<string>? prolog = null, RbType? ret_type = null, string? fallback_ret = null) {
      var saved_sb = sb;
      var saved_pre = pre_stmts;
      var prev_in_closure = in_closure_body;

      var prev_ret_type = closure_return_type;
      var prev_map = active_map_out_var;
      var prev_sel = active_select_out_var;

      in_closure_body = true;
      closure_return_type = ret_type;
      active_map_out_var = null;
      active_select_out_var = null;

      sb = new StringBuilder();
      pre_stmts = new Gee.ArrayList<string> ();
      sb.append(@"($param_str) => {\n");
      indent_level++;

      if (prolog != null) {
        foreach (var line in prolog) {
          emit_line(line);
        }
      }

      emit_stmt_list(body.statements);

      if (fallback_ret != null) {
        emit_line(fallback_ret);
      }
      indent_level--;
      var pad = string.nfill(indent_level * 4, ' ');
      sb.append(@"$pad}");
      var result = sb.str;

      sb = saved_sb;
      pre_stmts = saved_pre;
      in_closure_body = prev_in_closure;
      closure_return_type = prev_ret_type;
      active_map_out_var = prev_map;
      active_select_out_var = prev_sel;

      return result;
    }

  

    internal string emit_expr_unwrapped(Ir.Expr expr) {
      foreach (var f in LanguageFeature.features) {
        var ret = f.emit_expr_unwrapped(this, expr);

        if (ret != null) return ret;
      }

      if (expr is Ir.InlineValaExpr) {
        return ((Ir.InlineValaExpr) expr).raw_vala;
      }

      if (expr is Ir.StructInitExpr) {
        var sinit = (Ir.StructInitExpr) expr;
        bool use_empty = false;
        if (symtab.classes.has_key(sinit.struct_name)) {
          var sc = symtab.classes[sinit.struct_name];
          if (!sc.decl.is_external) {
            foreach (var m in sc.decl.methods) {
              if (m.is_constructor && m.name == "initialize") {
                if (m.params.size > 0 && m.params.get(0).default_value == null) {
                  use_empty = true;
                }
                break;
              }
            }
          }
        }
        var ctor_call = use_empty ? @"$(sinit.struct_name).empty ()" : @"$(sinit.struct_name) ()";
        var assigns = new Gee.ArrayList<string> ();
        foreach (var entry in sinit.field_values.entries) {
          var fname = escape_vala_ident(entry.key);
          var fval = emit_expr(entry.value);
          assigns.add(@"$fname = $fval");
        }
        if (assigns.size == 0) {
          return ctor_call;
        }
        return @"$ctor_call { $(string.joinv (", ", assigns.to_array ())) }";
      }


      if (expr is Ir.MethodRefExpr) {
        var mref = (Ir.MethodRefExpr) expr;

        if (mref.receiver != null) {
          return @"$(emit_expr (mref.receiver)).$(mref.method_name)";
        }

        if (current_class != null) {
          if (current_method != null && current_method.is_static) {
            return @"$(current_class.name).$(mref.method_name)";
          }
          return @"this.$(mref.method_name)";
        }
        return mref.method_name;
      }

      if (expr is Ir.TernaryExpr) {
        var tern = (Ir.TernaryExpr) expr;
        var cond_code = emit_truthy_condition(tern.cond);

        int pre_before = pre_stmts.size;
        var true_code = emit_expr(tern.true_expr);
        bool true_has_pre = (pre_stmts.size > pre_before);

        // Roll back `true_expr` pre_stmts so we can inspect `false_expr` cleanly
        var true_pre = new Gee.ArrayList<string> ();
        while (pre_stmts.size > pre_before) {
          true_pre.insert(0, pre_stmts.remove_at(pre_stmts.size - 1));
        }

        var false_code = emit_expr(tern.false_expr);
        bool false_has_pre = (pre_stmts.size > pre_before);

        var false_pre = new Gee.ArrayList<string> ();
        while (pre_stmts.size > pre_before) {
          false_pre.insert(0, pre_stmts.remove_at(pre_stmts.size - 1));
        }

        if (!true_has_pre && !false_has_pre) {
          return @"($cond_code ? $true_code : $false_code)";
        }

        // Branch has pre-statements (e.g. array/hash literal): emit short-circuiting `if/else`
        var tmp = @"_tern_$(temp_counter++)";
        var vtype = tern.inferred_type.kind != TypeKind.UNKNOWN
                    ? tern.inferred_type.to_vala_type()
                    : "RbValue";
        emit_pre_stmt(@"$vtype $tmp;");
        emit_pre_stmt(@"if ($cond_code) {");
        foreach (var line in true_pre) emit_pre_stmt("    " + line);
        emit_pre_stmt(@"    $tmp = $true_code;");
        emit_pre_stmt("} else {");
        foreach (var line in false_pre) emit_pre_stmt("    " + line);
        emit_pre_stmt(@"    $tmp = $false_code;");
        emit_pre_stmt("}");
        return tmp;
      }


      if (expr is Ir.SuperExpr) {
        var sup = (Ir.SuperExpr) expr;

        if (hoist_ctor_super && current_method != null && current_method.is_constructor) {
          for (int i = 0; i < sup.args.size; i++) {
            var val_code = emit_expr(sup.args.get(i));
            emit_pre_stmt(@"_super_arg_$i = $val_code;");
          }
          return "";
        }

        if (sup.use_gobject_construct) {
          var kv_parts = new Gee.ArrayList<string> ();

          foreach (var entry in sup.named_args.entries) {
            kv_parts.add(@"$(entry.key): $(emit_expr (entry.value))");
          }
          return @"Object ($(string.joinv (", ", kv_parts.to_array ())))";
        }

        var args_code = emit_arg_list(sup.args);

        if (current_method != null && current_method.is_constructor) {
          if (sup.named_ctor_name != null && sup.named_ctor_name.length > 0 && sup.named_ctor_name != "initialize") {
            return @"base.$(Sema.sanitize_rb_ident (sup.named_ctor_name)) ($args_code)";
          }
          return @"base ($args_code)";
        }


        var mname = current_method != null ? current_method.name : "";
        return @"base.$mname ($args_code)";
      }



      // Inside ValaEmitter.emit_expr_unwrapped (Ir.LambdaExpr):
      if (expr is Ir.LambdaExpr) {
        var lam = (Ir.LambdaExpr) expr;
        var header_names = new Gee.ArrayList<string> ();
        var prolog_casts = new Gee.ArrayList<string> ();

        for (int i = 0; i < lam.params.size; i++) {
          var p = lam.params.get(i);
          Ruby2Vala.debug(Ruby2Vala.debug_level(), "R2V", @"$(p.name)\n");
          string dir_prefix = (p.direction == Ir.ParamDirection.REF) ? "ref "
                  : (p.direction == Ir.ParamDirection.OUT) ? "out "
                  : "";
          if (p.expected_vala_type != null) {
              var raw_name = @"_sender_$i";
              header_names.add (@"$dir_prefix$raw_name");
              if (p.name != "_") {
                  var target_type = p.rb_type.to_vala_type ();
                  prolog_casts.add (@"var $(p.name) = ($target_type) $raw_name;");
              }
          } else {
              header_names.add (@"$dir_prefix$(p.name)");
          }

        }

        var expected_ret = lam.return_type;

        if (lam.expected_param_type != null && lam.expected_param_type.class_name != null) {
          var del = find_delegate(lam.expected_param_type.class_name);
          if (del != null) {
            expected_ret = del.return_type;
          }
        } else if (lam.inferred_type.kind == TypeKind.VOID) {
          expected_ret = new RbType(TypeKind.VOID);
        }



        bool needs_fallback_ret = false;

                if (expected_ret != null && expected_ret.kind != TypeKind.VOID && expected_ret.kind != TypeKind.UNKNOWN) {
          var stmts = lam.body.statements;

          if (stmts.size == 0) {
            needs_fallback_ret = true;
          }
          else {
            var last = stmts.get(stmts.size - 1);

            if (last is Ir.ExprStmt) {
              var estmt = (Ir.ExprStmt) last;
              if (!estmt.is_implicit_return && estmt.expr.inferred_type.kind != TypeKind.VOID) {
                estmt.is_implicit_return = true;
              }
              if (estmt.is_implicit_return &&
                  estmt.expr.inferred_type.kind != TypeKind.UNKNOWN &&
                  estmt.expr.inferred_type.kind != expected_ret.kind) {
                if (expected_ret.kind == TypeKind.DYNAMIC) {
                  estmt.expr.cast_to = RbType.dyn();
                } else if (estmt.expr.inferred_type.kind == TypeKind.DYNAMIC) {
                  estmt.expr.cast_to = expected_ret;
                }
              }
            }

            bool already_returns = (last is Ir.ReturnStmt) ||
                       (last is Ir.NextStmt) ||
                       (last is Ir.ExprStmt && ((Ir.ExprStmt) last).is_implicit_return);

            needs_fallback_ret = !already_returns;
          }
        }


        var param_str = string.joinv(", ", header_names.to_array());
        string? fallback_ret = null;

        
        if (needs_fallback_ret && expected_ret != null) {
          if (expected_ret.kind == TypeKind.DYNAMIC) {
            fallback_ret = expected_ret.is_nullable ? "return null;" : "return RbValue.NIL;";
          }

          else if (expected_ret.kind == TypeKind.INT || expected_ret.kind == TypeKind.FLOAT) {
            fallback_ret = "return 0;";
          }
          else if (expected_ret.kind == TypeKind.BOOL) {
            fallback_ret = "return false;";
          }
          else {
            fallback_ret = "return null;";
          }
        }
        //stderr.printf("LAMBDA_RET: exp_param=%s ret=%s\n", lam.expected_param_type != null ? (lam.expected_param_type.class_name ?? "no_cls") : "NULL", expected_ret != null ? expected_ret.kind.to_string() : "NULL");
        return render_closure_body(param_str, lam.body, prolog_casts, expected_ret, fallback_ret);
      }

      // yield block_given?
      if (expr is Ir.YieldExpr) {
        var y = (Ir.YieldExpr) expr;
        var bname = (current_method != null && current_method.block_param_name != null)
                    ? current_method.block_param_name
                    : null;
        if (bname == null) {
          emit_pre_stmt("throw new RubyError.RUNTIME (\"no block given (yield)\");");
          return "null";
        }
        emit_pre_stmt(@"if ($bname == null) { throw new RubyError.RUNTIME (\"no block given (yield)\"); }");
        return @"$bname ($(emit_arg_list (y.args)))";
      }

  


      if (expr is Ir.InterpolatedStringExpr) {
        var interp = (Ir.InterpolatedStringExpr) expr;

        if (interp.parts.size == 0) return "\"\"";
        var cat = new StringBuilder("(");

        for (int i = 0; i < interp.parts.size; i++) {
          if (i > 0) cat.append(" + ");
          cat.append(emit_as_string(interp.parts.get(i)));
        }
        cat.append(")");
        return cat.str;
      }

      if (expr is Ir.InlineAssignExpr) {
        var ia = (Ir.InlineAssignExpr) expr;
        var target = escape_vala_ident(format_target_var(ia.target_kind, ia.target_name));
        var rhs = emit_expr(ia.value);
        if (ia.target_kind == Ir.AssignTargetKind.LOCAL && ia.is_first_declaration) {
          var vt = ia.inferred_type.to_vala_type();
          string def_val = (ia.inferred_type.kind == TypeKind.INT || ia.inferred_type.kind == TypeKind.FLOAT ||
                            ia.inferred_type.kind == TypeKind.CINT || Sema.TypeAnalyzer.is_c_scalar_class(ia.inferred_type))
                           ? "0" : (ia.inferred_type.kind == TypeKind.BOOL ? "false" : "null");
          emit_pre_stmt(@"$vt $target = $def_val;");
        }
        return @"($target = $rhs)";
      }


      if (expr is Ir.CompoundAssignExpr) {
        var ca = (Ir.CompoundAssignExpr) expr;
        var target = format_target_var(ca.target_kind, ca.target_name);
        var rhs = emit_expr(ca.value);
        emit_pre_stmt(@"$target $(ca.op)= $rhs;");
        return target;
      }

      if (expr is Ir.NotExpr) {
        var ne = (Ir.NotExpr) expr;
        return @"(!($(emit_truthy_condition (ne.inner))))";
      }



      if (expr is Ir.LiteralExpr) {
        return ((Ir.LiteralExpr)expr).raw_value;
      }

     if (expr is Ir.VarRefExpr) {
       var v = (Ir.VarRefExpr)expr;

       if (v.name == "$?") {
         return "RubyRuntime.last_status";
       }

       if (v.name == "self") {
         if (current_class == null) {
           return in_r2v_main_run ? "this" : "R2VMain.instance";
         }
         return (current_method != null && current_method.is_static)
                ? current_class.name
                : "this";
       }

       if (v.kind == Ir.AssignTargetKind.IVAR) {
         var raw = v.name.substring(1);
         if (current_class == null) {
           return in_r2v_main_run ? @"this._$raw" : @"R2VMain.instance._$raw";
         }
         return (current_class.is_struct || is_auto_accessor_property(current_class, raw))
              ? @"this.$(escape_vala_ident (raw))"
              : @"this._$raw";

       }

       if (v.kind == Ir.AssignTargetKind.CVAR) {
         return "_s_" + v.name.substring(2);
       }
       return escape_vala_ident(v.name);
     }




      if (expr is Ir.BinaryExpr) {
        var bin = (Ir.BinaryExpr) expr;

        if ((bin.op == "%" || bin.op == "*") && bin.left.inferred_type.kind == TypeKind.STRING) {
          var str_call = new Ir.CallExpr();
          str_call.receiver = bin.left;
          str_call.method_name = bin.op;
          str_call.args.add(bin.right);
          return emit_call(str_call);
        }


        if (bin.resolved_method != null) {

          
          var l = emit_expr(bin.left);
          var r = emit_expr(bin.right);
          var mname = bin.resolved_method.emit_name ?? Sema.sanitize_rb_ident(bin.resolved_method.name);
          if ((mname == "_op_cmp" || mname == "compare") && bin.op != "<=>") {
            return @"($l.$mname ($r) $(bin.op) 0)";
          }
          return @"$l.$mname ($r)";
        }


/*
        if (bin.op == "||" && bin.inferred_type.kind != TypeKind.BOOL) {
          var l = emit_expr(bin.left);
          var r = emit_expr(bin.right);
          return @"($l != null ? $l : $r)";
        }

        if (bin.op == "&&" || bin.op == "||") {
          var lhs = emit_as_bool(bin.left);
          var rhs = emit_as_bool(bin.right);
          return @"($lhs $(bin.op) $rhs)";
        }
        */
        
                   if (bin.op == "&&") {
          if (bin.inferred_type.kind == TypeKind.BOOL) {
            var lhs_b = emit_as_bool(bin.left);
            int pre_before = pre_stmts.size;
            var rhs_b = emit_as_bool(bin.right);
            if (pre_stmts.size == pre_before) {
              return @"($lhs_b && $rhs_b)";
            }
            var rhs_pre = new Gee.ArrayList<string> ();
            while (pre_stmts.size > pre_before) {
              rhs_pre.insert(0, pre_stmts.remove_at(pre_stmts.size - 1));
            }
            var tmp = @"_and_$(temp_counter++)";
            emit_pre_stmt(@"bool $tmp = false;");
            emit_pre_stmt(@"if ($lhs_b) {");
            foreach (var line in rhs_pre) emit_pre_stmt("    " + line);
            emit_pre_stmt(@"    $tmp = $rhs_b;");
            emit_pre_stmt("}");
            return tmp;
          }

          var cond = emit_as_bool(bin.left);
          int pre_before = pre_stmts.size;
          var rhs = emit_expr(bin.right);
          if (pre_stmts.size == pre_before) {
            return @"($cond ? $rhs : null)";
          }
          var rhs_pre = new Gee.ArrayList<string> ();
          while (pre_stmts.size > pre_before) {
            rhs_pre.insert(0, pre_stmts.remove_at(pre_stmts.size - 1));
          }
          var tmp = @"_and_$(temp_counter++)";
          var vtype = bin.inferred_type.kind != TypeKind.UNKNOWN ? bin.inferred_type.to_vala_type() : "RbValue";
          emit_pre_stmt(@"$vtype $tmp = null;");
          emit_pre_stmt(@"if ($cond) {");
          foreach (var line in rhs_pre) emit_pre_stmt("    " + line);
          emit_pre_stmt(@"    $tmp = $rhs;");
          emit_pre_stmt("}");
          return tmp;
        }

        if (bin.op == "||") {
          if (bin.inferred_type.kind == TypeKind.BOOL) {
            var lhs_b = emit_as_bool(bin.left);
            int pre_before = pre_stmts.size;
            var rhs_b = emit_as_bool(bin.right);
            if (pre_stmts.size == pre_before) {
              return @"($lhs_b || $rhs_b)";
            }
            var rhs_pre = new Gee.ArrayList<string> ();
            while (pre_stmts.size > pre_before) {
              rhs_pre.insert(0, pre_stmts.remove_at(pre_stmts.size - 1));
            }
            var tmp = @"_or_$(temp_counter++)";
            emit_pre_stmt(@"bool $tmp = true;");
            emit_pre_stmt(@"if (!($lhs_b)) {");
            foreach (var line in rhs_pre) emit_pre_stmt("    " + line);
            emit_pre_stmt(@"    $tmp = $rhs_b;");
            emit_pre_stmt("}");
            return tmp;
          }

          bool is_simple_lhs = (bin.left is Ir.VarRefExpr ||
                                bin.left is Ir.LiteralExpr ||
                                bin.left is Ir.GlobalRefExpr);

          bool lhs_boxed = (bin.left.cast_to != null &&
                            bin.left.cast_to.kind == TypeKind.DYNAMIC &&
                            bin.left.inferred_type.kind != TypeKind.DYNAMIC &&
                            bin.left.inferred_type.kind != TypeKind.UNKNOWN);

          var l_raw = emit_expr_unwrapped(bin.left);
          if (!is_simple_lhs) {
            var tmp_l = @"_orl_$(temp_counter++)";
            emit_pre_stmt(@"var $tmp_l = $l_raw;");
            l_raw = tmp_l;
          }

          var l_boxed = lhs_boxed
                        ? apply_cast(l_raw, bin.left.inferred_type, bin.left.cast_to)
                        : l_raw;

          
          bool is_scalar_type = (bin.left.inferred_type.kind == TypeKind.INT ||
                                 bin.left.inferred_type.kind == TypeKind.FLOAT ||
                                 (bin.left.inferred_type.kind == TypeKind.CLASS &&
                                  (bin.left.inferred_type.class_name == "int64" ||
                                   bin.left.inferred_type.class_name == "double" ||
                                   Sema.TypeAnalyzer.is_c_scalar_class(bin.left.inferred_type))));
          if (is_scalar_type && !bin.left.inferred_type.is_nullable) {
            return l_boxed;
          }

          bool is_non_null_scalar = !bin.left.inferred_type.is_nullable &&
                                    (bin.left.inferred_type.kind == TypeKind.INT ||
                                     bin.left.inferred_type.kind == TypeKind.FLOAT ||
                                     (bin.left.inferred_type.kind == TypeKind.CLASS &&
                                      (bin.left.inferred_type.class_name == "int64" ||
                                       bin.left.inferred_type.class_name == "double" ||
                                       Sema.TypeAnalyzer.is_c_scalar_class(bin.left.inferred_type))));

          if (is_non_null_scalar) {
            return l_boxed;
          }

          bool non_bool_static = (bin.left.inferred_type.kind != TypeKind.BOOL &&
                                  bin.left.inferred_type.kind != TypeKind.DYNAMIC &&
                                  bin.left.inferred_type.kind != TypeKind.UNKNOWN);
          var cond = non_bool_static
                     ? @"($l_raw != null)"
                     : @"RbValue.is_truthy ($l_raw)";

          int pre_before = pre_stmts.size;
          var r = emit_expr(bin.right);
          if (pre_stmts.size == pre_before) {
            return @"($cond ? $l_boxed : $r)";
          }

          var rhs_pre = new Gee.ArrayList<string> ();
          while (pre_stmts.size > pre_before) {
            rhs_pre.insert(0, pre_stmts.remove_at(pre_stmts.size - 1));
          }
          var tmp = @"_or_$(temp_counter++)";
          var vtype = bin.inferred_type.kind != TypeKind.UNKNOWN ? bin.inferred_type.to_vala_type() : "RbValue";
          emit_pre_stmt(@"$vtype $tmp;");
          emit_pre_stmt(@"if ($cond) {");
          emit_pre_stmt(@"    $tmp = $l_boxed;");
          emit_pre_stmt("} else {");
          foreach (var line in rhs_pre) emit_pre_stmt("    " + line);
          emit_pre_stmt(@"    $tmp = $r;");
          emit_pre_stmt("}");
          return tmp;
        }

        if ((bin.op == "==" || bin.op == "!=") &&
            bin.left.inferred_type.kind == TypeKind.ARRAY &&
            bin.right.inferred_type.kind == TypeKind.ARRAY) {
          var l = emit_expr(bin.left);
          var r = emit_expr(bin.right);
          return bin.op == "==" ? @"RubyRuntime.list_eq ($l, $r)" : @"(!RubyRuntime.list_eq ($l, $r))";
        }


        if (bin.left.inferred_type.kind == TypeKind.DYNAMIC && bin.op == "+") {
          var l = emit_expr(bin.left);
          var r = emit_expr(bin.right);
          return @"$l.add ($r)";
        }

     if (bin.op == "<=>") {
       var l = emit_expr(bin.left);
       var r = emit_expr(bin.right);
       if (bin.left.inferred_type.kind == TypeKind.STRING) {
         return @"((int64) strcmp ($l, $r))";
       }
       return @"((int64) (($l > $r ? 1 : 0) - ($l < $r ? 1 : 0)))";
     }


        if (bin.op == "<" || bin.op == "<=" || bin.op == ">" || bin.op == ">=") {
          var l = emit_expr(bin.left);
          var r = emit_expr(bin.right);
          if (bin.left.inferred_type.is_nullable && !bin.right.inferred_type.is_nullable) {
            return @"($l != null && $l $(bin.op) $r)";
          }
          return @"($l $(bin.op) $r)";
        }


        if ((bin.op == "==" || bin.op == "!=") &&
            bin.left.inferred_type.kind == TypeKind.ARRAY &&
            bin.right.inferred_type.kind == TypeKind.ARRAY) {
          var l = emit_expr(bin.left);
          var r = emit_expr(bin.right);
          return bin.op == "==" ? @"RubyRuntime.list_eq ($l, $r)" : @"(!RubyRuntime.list_eq ($l, $r))";
        }

        // `x == nil` / `x != nil` -> `(x == null)` / `(x != null)`
        // `x == nil` / `x != nil` -> `(x == null)` / `(x != null)`
        if (bin.op == "==" || bin.op == "!=") {
          if (bin.right.inferred_type.kind == TypeKind.NIL) {
            var l = emit_expr(bin.left);
            if (bin.left.inferred_type.kind == TypeKind.DYNAMIC) {
              return bin.op == "=="
                     ? @"($l == null || $l.is_nil ())"
                     : @"($l != null && !$l.is_nil ())";
            }
            return @"($l $(bin.op) null)";
          }

          if (bin.left.inferred_type.kind == TypeKind.NIL) {
            var r = emit_expr(bin.right);
            if (bin.right.inferred_type.kind == TypeKind.DYNAMIC) {
              return bin.op == "=="
                     ? @"($r == null || $r.is_nil ())"
                     : @"($r != null && !$r.is_nil ())";
            }
            return @"(null $(bin.op) $r)";
          }

          // Dynamic `RbValue` equality against static scalars, strings, or another `RbValue`
          var lk = bin.left.inferred_type.kind;
          var rk = bin.right.inferred_type.kind;
          if (lk == TypeKind.DYNAMIC || rk == TypeKind.DYNAMIC) {
            bool dyn_left = (lk == TypeKind.DYNAMIC);
            var dyn_expr = dyn_left ? bin.left : bin.right;
            var other_expr = dyn_left ? bin.right : bin.left;
            var other_k = other_expr.inferred_type.kind;

            var d_code = emit_expr(dyn_expr);
            var o_code = emit_expr(other_expr);
            var d_tmp = @"_eqd_$(temp_counter++)";
            emit_pre_stmt(@"var $d_tmp = $d_code;");

            string eq_cond;
            if (other_k == TypeKind.DYNAMIC) {
              eq_cond = @"RbValue.equals ($d_tmp, $o_code)";
            } else if (other_k == TypeKind.INT || Sema.TypeAnalyzer.is_c_scalar_class(other_expr.inferred_type)) {
              eq_cond = @"($d_tmp != null && $d_tmp.is_int () && $d_tmp.to_i () == $o_code)";
            } else if (other_k == TypeKind.FLOAT) {
              eq_cond = @"($d_tmp != null && ($d_tmp.is_float () || $d_tmp.is_int ()) && $d_tmp.to_f () == $o_code)";
            } else if (other_k == TypeKind.BOOL) {
              eq_cond = @"($d_tmp != null && $d_tmp.is_bool () && $d_tmp.to_b () == $o_code)";
            } else if (other_k == TypeKind.STRING) {
              eq_cond = @"($d_tmp != null && $d_tmp.is_string () && $d_tmp.to_s () == $o_code)";
            } else {
              eq_cond = @"($d_tmp != null && $d_tmp.as_object () == $o_code)";
            }
            return (bin.op == "==") ? eq_cond : @"(!($eq_cond))";
          }
        }


        var l = emit_expr(bin.left);
        var r = emit_expr(bin.right);
        return @"($l $(bin.op) $r)";
      }


      if (expr is Ir.ArrayExpr) {
        var arr = (Ir.ArrayExpr)expr;
        var vtype = arr.inferred_type.to_vala_type();
        if (vtype.has_suffix("?")) vtype = vtype.substring(0, vtype.length - 1);
        var tmp = @"_arr_$(temp_counter++)";
        emit_pre_stmt(@"var $tmp = new $vtype ();");

        foreach (var el in arr.elements) {
          emit_pre_stmt(@"$tmp.add ($(emit_expr (el)));");
        }
        return tmp;
      }

      if (expr is Ir.HashExpr) {
        var hash = (Ir.HashExpr) expr;
        string k_type = (hash.inferred_type.type_args.size > 0 &&
                         hash.inferred_type.type_args.get(0).kind != TypeKind.UNKNOWN)
                        ? hash.inferred_type.type_args.get(0).to_generic_arg()
                        : "string";
        string v_type = (hash.inferred_type.type_args.size > 1 &&
                         hash.inferred_type.type_args.get(1).kind != TypeKind.UNKNOWN)
                        ? hash.inferred_type.type_args.get(1).to_generic_arg()
                        : "RubyRuntime.RbValue?";

        var tmp = @"_map_$(temp_counter++)";
        emit_pre_stmt(@"var $tmp = new Gee.HashMap<$k_type,$v_type> ();");

        foreach (var entry in hash.entries) {
          var k = emit_expr(entry.key);
          var v = emit_expr(entry.value);
          emit_pre_stmt(@"$tmp[$k] = $v;");
        }
        return tmp;
      }



      if (expr is Ir.CallExpr) {
        return emit_call((Ir.CallExpr)expr);
      }

      if (expr is Ir.OrAssignExpr) {
        return emit_or_assign((Ir.OrAssignExpr) expr);
      }


      return "null";
    }

    internal bool resolve_is_backing_field (Ir.ClassDecl cls, string name) {
      var field_name = @"_$name";

      foreach (var f in cls.fields) {
        if (f.name == field_name) {
          return true;
        }
      }
      return false;
    }
    
    private void hoist_locals_in_block (Ir.Block blk, Gee.HashSet<string> hoisted) {
      foreach (var s in blk.statements) {
        if (s is Ir.AssignStmt) {
          var a = (Ir.AssignStmt) s;
          if (a.target_kind == Ir.AssignTargetKind.LOCAL && a.is_first_declaration &&
              a.value.inferred_type.kind != TypeKind.UNKNOWN &&
              a.value.inferred_type.kind != TypeKind.VOID &&
              a.value.inferred_type.kind != TypeKind.NIL) {
            var vname = escape_vala_ident(a.target_name);
            if (!hoisted.contains(vname)) {
              hoisted.add(vname);
              var vt = (a.explicit_type ?? a.value.inferred_type);
              string vtype = vt.to_vala_type();
              string def_val = (vt.kind == TypeKind.INT || vt.kind == TypeKind.FLOAT || vt.kind == TypeKind.CINT ||
                                Sema.TypeAnalyzer.is_c_scalar_class(vt)) ? "0"
                               : (vt.kind == TypeKind.BOOL ? "false" : "null");
              emit_line(@"$vtype $vname = $def_val;");
            }
            a.is_first_declaration = false;
          }
        } else if (s is Ir.IfStmt) {
          var ifs = (Ir.IfStmt) s;
          if (ifs.then_block != null) hoist_locals_in_block(ifs.then_block, hoisted);
          if (ifs.else_block != null) hoist_locals_in_block(ifs.else_block, hoisted);
        } else if (s is Ir.WhileStmt) {
          var ws = (Ir.WhileStmt) s;
          if (ws.body != null) hoist_locals_in_block(ws.body, hoisted);
        } else if (s is Ir.ForStmt) {
          var fs = (Ir.ForStmt) s;
          if (fs.body != null) hoist_locals_in_block(fs.body, hoisted);
        }
      }
    }
    

    public struct CallEmitterContext {
      public string? rcode;
      public string? emitted;
      public TypeKind? rkind;
      public Ir.CallExpr? call;
      public Ir.Expr? receiver {get { return call.receiver;}}
      public Ir.ClassDecl? iface;
      public ValaEmitter emitter;
      public string? method_name {get { return call.method_name;}}
      public string? sane_method_name { owned get { return call.sane_method_name; }}

      public string? stop(string emitted_str) {
        //stdout.printf(@"CallEmitter: STOP\n  -- $(emitted_str)\n");
        if (!is_stopped) emitted = emitted_str;
        this.is_stopped = true;
        return(emitted);
      }

      public string emit_expr(Ir.Expr expr) {
        return emitter.emit_expr(expr);
      }

      public void emit_pre_stmt(string line) {
        emitter.emit_pre_stmt(line);
      }

      public void emit_line(string line) {
        emitter.emit_line(line);
      }

      public bool is_property_access {
        get {
          return call.is_property_access;
        }
      }

      public Gee.ArrayList<Ruby2Vala.Ir.Expr> args {
        get {
          return call.args;
        }
      }

      public bool is_stopped;
    }

    private Gee.HashMap<Ir.CallExpr, string> call_emit_cache = new Gee.HashMap<Ir.CallExpr, string> ();

    public class CallEmitter : Object {
      public unowned string? description {get; construct set;}
      public class CallEmitter singleton;
      public static GLib.GenericArray<CallEmitter> emitters {
        get; set; default = new GLib.GenericArray<CallEmitter>();
      }

      public bool _is_registered = false;
      public bool is_registered {get {return _is_registered;}}
      public string name {
        get {
          return get_type().name();
        }
      }

      construct {
        singleton = this;
        retained_emitters.add(this);
        _emitters.add(this);
      }

      private static bool core_registered = false;
      private static Gee.ArrayList<CallEmitter> retained_emitters = new Gee.ArrayList<CallEmitter> ();

      public static void register_core_emitters () {
        if (core_registered) return;
        core_registered = true;
        new PropertyCallEmitter ();
        new JsonCallEmitter ();
        new CollectionCallEmitter ();
        new HashOperationCallEmitter ();
        new StringCallEmitter ();
        new LoopIterationCallEmitter ();
        new ProcessCallEmitter ();
        new ExceptionCallEmitter ();
        new CoreCallEmitter (); // Strictly last: general method & constructor fallback
      }



      public CallEmitter(string? desc=null) {
        Object(description : desc);
      }

      public string to_string() {
        return @"$(name)\n  $(description)";
      }

      public void register(ValaEmitter e) {
        if (is_registered) return;
        Ruby2Vala.debug(Ruby2Vala.debug_level(), "R2V", @"\nCallEmitter: register\n  -- $(this)\n");
        _is_registered = true;
        e.add_call_emitter_handle((ref ctx)=>{
          return emit(ref ctx);
        });
      }

      public string? emit(ref CallEmitterContext ctx) {
        if (ctx.is_stopped) return ctx.emitted;
        Ruby2Vala.debug(Ruby2Vala.debug_level(), "R2V", @"\nCallEmitter: BEGIN\n  -- $(name)\n  $(description)\n");

        if (ctx.call.receiver != null) {
          if (ctx.rcode == null) {
            ctx.rcode = ctx.emit_expr(ctx.call.receiver);
            if (ctx.rcode == "ARGV") ctx.rcode = "RubyRuntime._argv_";
            ctx.rkind = ctx.receiver.inferred_type.kind;
          }

          var res = receiver(ref ctx);
          if (res != null) {
            ctx.emitted = res;
            ctx.is_stopped = true;
          }
          return res;
        }
        else {
          var ret = self(ref ctx);
          if (ret != null) {
            ctx.emitted = ret;
            ctx.is_stopped = true;
          }
          return ret;
        }
      }



      public signal string self(ref CallEmitterContext ctx);

      public signal string receiver(ref CallEmitterContext ctx);

    }


    public class ToSCallEmitter : CallEmitter {
      construct {
        self.connect((ref ctx) => {

        });
      }
    }


    private Gee.HashSet<string> registered_emitter_types = new Gee.HashSet<string> ();

    private void register_call_emitters() {
      foreach (var ce in CallEmitter.emitters) {
        if (!ce.is_registered && !registered_emitter_types.contains(ce.name)) {
          registered_emitter_types.add(ce.name);
          ce.register(this);
        }
      }
    }


    public delegate string DispatchCallCallback (ref CallEmitterContext ctx);

    public class Dispatcher {
      public signal string dispatch_emit_call(ref CallEmitterContext ctx);

    }

    private Dispatcher _dispatcher = new Dispatcher();

    public ulong add_call_emitter_handle (owned DispatchCallCallback cb) {
      return _dispatcher.dispatch_emit_call.connect((ref ctx) => cb(ref ctx));
    }

    private string emit_call_arg (Ir.Expr arg) {
      var code = emit_expr(arg);

      if (arg.pass_direction == Ir.ParamDirection.OUT) {
        return @"out $code";
      }

      if (arg.pass_direction == Ir.ParamDirection.REF) {
        return @"ref $code";
      }
      return code;
    }

    private bool begin_rescue_has_return (Ir.BeginRescueStmt br) {
      if (block_contains_return(br.try_block))  return true;

      foreach (var rc in br.rescues) {
        if (block_contains_return(rc.body))  return true;
      }
      return false;
    }

    private string box_to_rb_value (string code, RbType t) {
      switch (t.kind) {
      case TypeKind.INT
        : return @"new RbValue.from_int ($code)";

      case TypeKind.FLOAT
        : return @"new RbValue.from_float ($code)";

      case TypeKind.BOOL
        : return @"RbValue.of_bool ($code)";

      case TypeKind.STRING
        : return @"new RbValue.from_string ($code)";

      case TypeKind.NIL
        : return "null";

      case TypeKind.DYNAMIC
        : case TypeKind.UNKNOWN
        : return code;
      default: return is_fundamental_instance(t)
              ? @"new RbValue.from_instance ($code)"
              : @"new RbValue.from_object ($code)";
      }
    }

    private static bool call_has_keywords (Ir.CallExpr call) {
      foreach (var a in call.args) {
        if (a is Ir.KeywordArgExpr || a is Ir.AssocSplatExpr) {
          return true;
        }
      }
      return false;
    }

    internal string emit_call_arg_list (Ir.CallExpr call) {
      var target = call.resolved_method;
      bool has_kw = call_has_keywords(call);

      int rest_idx = -1;
      int first_kw_idx = -1;
      int kw_rest_idx = -1;

      if (target != null) {
        for (int j = 0; j < target.params.size; j++) {
          if (target.params[j].is_rest && rest_idx == -1) {
            rest_idx = j;
          }

          if (target.params[j].is_keyword && first_kw_idx == -1) {
            first_kw_idx = j;
          }

          if (target.params[j].is_keyword_rest && kw_rest_idx == -1) {
            kw_rest_idx = j;
          }
        }
      }

      // Fast path: pure positional call with no splats, rest params, keywords, or kwargs
      if (!call.has_splat && !has_kw && rest_idx == -1 && first_kw_idx == -1 && kw_rest_idx == -1) {
        return emit_arg_list(call.args);
      }

      var out_parts = new Gee.ArrayList<string> ();

      // Case 0: External Vala `...` varargs (e.g. `Gtk::Window.new(title: "Hi")`)
      if (target != null && target.has_varargs) {
        foreach (var a in call.args) {
          if (a is Ir.KeywordArgExpr) {
            var kw = (Ir.KeywordArgExpr) a;
            out_parts.add(@"$(escape_vala_ident (kw.key)): $(emit_expr (kw.value))");
          }
          else {
            out_parts.add(emit_call_arg(a));
          }
        }
        return string.joinv(", ", out_parts.to_array());
      }

      // Split positional arguments from keyword / assoc-splat arguments
      var pos_args = new Gee.ArrayList<Ir.Expr> ();
      var kw_map = new Gee.HashMap<string, Ir.Expr> ();
      var extra_kw_items = new Gee.ArrayList<Ir.Expr> ();

      var declared_kw_names = new Gee.HashSet<string> ();

      if (target != null) {
        foreach (var p in target.params) {
          if (p.is_keyword) {
            declared_kw_names.add(p.name);
          }
        }
      }

      foreach (var a in call.args) {
        if (a is Ir.KeywordArgExpr) {
          var kw = (Ir.KeywordArgExpr) a;

          if (declared_kw_names.contains(kw.key)) {
            kw_map[kw.key] = kw.value;
          }
          else {
            extra_kw_items.add(kw);
          }
        }
        else if (a is Ir.AssocSplatExpr) {
          extra_kw_items.add(a);
        }
        else {
          pos_args.add(a);
        }
      }

            // 1. Emit positional & `*rest` arguments
      if (rest_idx != -1) {
        int fixed_end = int.min(pos_args.size, rest_idx);

        for (int i = 0; i < fixed_end; i++) {
          out_parts.add(emit_call_arg(pos_args[i]));
        }

        int first_kw_or_end = (first_kw_idx != -1)
                              ? first_kw_idx
                              : ((kw_rest_idx != -1) ? kw_rest_idx : target.params.size);
        int trailing_after_rest = int.max(0, first_kw_or_end - (rest_idx + 1));
        int rest_end = int.max(rest_idx, pos_args.size - trailing_after_rest);
        int remaining = rest_end - rest_idx;

        var rest_param = target.params[rest_idx];
        var target_elem_t = rest_param.rb_type.element_type ?? RbType.dyn();
        string gee_vtype = to_gee_elem_type(target_elem_t);
        if (target_elem_t.kind == TypeKind.CLASS && target_elem_t.class_name != null &&
            target != null && target.generic_params.contains(target_elem_t.class_name)) {
          int gp_idx = target.generic_params.index_of(target_elem_t.class_name);
          if (gp_idx >= 0 && gp_idx < call.call_type_args.size) {
            gee_vtype = call.call_type_args.get(gp_idx);
          }
        }

        if (remaining <= 0) {
          out_parts.add(@"new Gee.ArrayList<$gee_vtype> ()");
        }
        else if (remaining == 1 && pos_args[rest_idx] is Ir.SplatExpr) {
          var sp = (Ir.SplatExpr) pos_args[rest_idx];
          var sp_code = emit_expr(sp.expr);
          var sp_elem_t = sp.expr.inferred_type.element_type;

          if (target_elem_t.kind == TypeKind.DYNAMIC && sp_elem_t != null && sp_elem_t.kind != TypeKind.DYNAMIC) {
            var tmp = @"_splat_$(temp_counter++)";
            emit_pre_stmt(@"    var $tmp = new Gee.ArrayList<RbValue> ();");
            emit_pre_stmt(@"    foreach (var _el in $sp_code) { $tmp.add ($(box_to_rb_value ("_el ", sp_elem_t))); }");
            out_parts.add(tmp);
          }
          else {
            out_parts.add(sp_code);
          }
        }
        else if (!call.has_splat) {
          var rest_items = new Gee.ArrayList<string> ();

          for (int i = rest_idx; i < rest_end; i++) {
            rest_items.add(emit_expr(pos_args[i]));
          }
          var items_str = string.joinv(", ", rest_items.to_array());
          out_parts.add(@"new Gee.ArrayList<$gee_vtype>.wrap ({ $items_str })");
        }
        else {
          var tmp = @"_splat_$(temp_counter++)";
          emit_pre_stmt(@"    var $tmp = new Gee.ArrayList<$gee_vtype> ();");

          for (int i = rest_idx; i < rest_end; i++) {
            var a = pos_args[i];

            if (a is Ir.SplatExpr) {
              var sp = (Ir.SplatExpr) a;
              var sp_code = emit_expr(sp.expr);
              var sp_elem_t = sp.expr.inferred_type.element_type;

              if (target_elem_t.kind == TypeKind.DYNAMIC && sp_elem_t != null && sp_elem_t.kind != TypeKind.DYNAMIC) {
                emit_pre_stmt(@"    foreach (var _el in $sp_code) { $tmp.add ($(box_to_rb_value ("_el ", sp_elem_t))); }");
              }
              else {
                emit_pre_stmt(@"    $tmp.add_all ($sp_code);");
              }
            }
            else {
              emit_pre_stmt(@"    $tmp.add ($(emit_expr (a)));");
            }
          }
          out_parts.add(tmp);
        }

                // Emit any trailing positional parameters after `*rest` (e.g. `&block`)
        for (int i = rest_end; i < pos_args.size; i++) {
          out_parts.add(emit_call_arg(pos_args[i]));
        }
      }
      else {
        int param_cursor = 0;

        for (int i = 0; i < pos_args.size; i++) {
          var a = pos_args[i];

          if (a is Ir.SplatExpr) {
            var sp = (Ir.SplatExpr) a;
            var sp_code = emit_expr(sp.expr);
            int needed = (target != null) ? (target.params.size - param_cursor) : 1;

            for (int k = 0; k < needed; k++) {
              out_parts.add(@"$sp_code.get ($k)");
              param_cursor++;
            }
          }
          else {
            out_parts.add(emit_call_arg(a));
            param_cursor++;
          }
        }
      }



      // 2. Emit declared keyword parameters in target signature order (filling omitted defaults)
      if (target != null) {
        foreach (var p in target.params) {
          if (!p.is_keyword) continue;

          if (kw_map.has_key(p.name)) {
            out_parts.add(emit_expr(kw_map[p.name]));
          }
          else if (p.default_value != null) {
            out_parts.add(emit_expr(p.default_value));
          }
        }
      }

      // 3. Emit `**kwargs` (`Gee.HashMap<string, V>`) parameter
      if (target != null && kw_rest_idx != -1) {
        var kw_rest_param = target.params[kw_rest_idx];
        var val_t = (kw_rest_param.rb_type.type_args.size >= 2) ? kw_rest_param.rb_type.type_args.get(1) : RbType.dyn();
        var gee_val_vtype = to_gee_elem_type(val_t);

        if (extra_kw_items.size == 0) {
          out_parts.add(@"new Gee.HashMap<string, $gee_val_vtype> ()");
        }
        else if (extra_kw_items.size == 1 && extra_kw_items[0] is Ir.AssocSplatExpr) {
          var asp = (Ir.AssocSplatExpr) extra_kw_items[0];
          out_parts.add(emit_expr(asp.expr));
        }
        else {
          var tmp = @"_kw_$(temp_counter++)";
          emit_pre_stmt(@"    var $tmp = new Gee.HashMap<string, $gee_val_vtype> ();");

          foreach (var item in extra_kw_items) {
            if (item is Ir.KeywordArgExpr) {
              var kw = (Ir.KeywordArgExpr) item;
              var val_code = emit_expr(kw.value);

              if (val_t.kind == TypeKind.DYNAMIC && kw.value.inferred_type.kind != TypeKind.DYNAMIC) {
                val_code = box_to_rb_value(val_code, kw.value.inferred_type);
              }
              emit_pre_stmt(@"    $tmp.set (\"$(kw.key)\", $val_code);");
            }
            else if (item is Ir.AssocSplatExpr) {
              var asp = (Ir.AssocSplatExpr) item;

              if (asp.expr != null) {
                emit_pre_stmt(@"    $tmp.set_all ($(emit_expr (asp.expr)));");
              }
            }
          }
          out_parts.add(tmp);
        }
      }

      return string.joinv(", ", out_parts.to_array());
    }

    private string emit_call (Ir.CallExpr call) {
      if (call_emit_cache.has_key(call)) {
        return call_emit_cache[call];
      }

      int pre_before = pre_stmts.size;
      var ctx = CallEmitterContext() {
        call  = call,
        emitted = null,
        iface = current_class,
        emitter = this
      };

      foreach (var ce in CallEmitter.emitters) {
        ce.emit(ref ctx);
      }

      string res = ctx.is_stopped
                   ? (ctx.emitted ?? "")
                   : @"$(call.sane_method_name) ($(emit_call_arg_list (call)))";
      if (pre_stmts.size == pre_before) {
        call_emit_cache[call] = res;
      }
      return res;
    }




    internal void emit_stmt_into_pre_stmts (Ir.Stmt stmt, int base_indent = 1) {
      var saved_sb = sb;
      int saved_indent = indent_level;
      bool prev_suppress = _suppress_line_directives;
      sb = new StringBuilder();
      indent_level = base_indent;
      _suppress_line_directives = true;

      emit_stmt(stmt);

      _suppress_line_directives = prev_suppress;
      var rendered = sb.str;
      sb = saved_sb;
      indent_level = saved_indent;



      if (rendered.length > 0) {
        // Trim trailing newline and push each indented line into pre_stmts
        var trimmed = rendered.has_suffix("\n") ? rendered.substring(0, rendered.length - 1) : rendered;

        foreach (var line in trimmed.split("\n")) {
          emit_pre_stmt(line);
        }
      }
    }

    internal string emit_map_loop (Ir.CallExpr call, string rcode) {
      var item_var = call.block_params.size > 0 ? call.block_params.get(0) : "_item";
      var out_var = @"_map_$(temp_counter++)";
      item_var = escape_vala_ident(item_var);
      bool is_vala_arr = (call.inferred_type.kind == TypeKind.VALA_ARRAY);

      if (is_vala_arr) {
        var elem_type = call.inferred_type.type_args.size > 0
                        ? call.inferred_type.type_args.get(0).to_vala_type()
                        : "RbValue";
        emit_pre_stmt(@"$elem_type[] $out_var = {};");
      }
      else {
        var list_type = call.inferred_type.to_vala_type();
        emit_pre_stmt(@"var $out_var = new $list_type ();");
      }

      // Save outer loop context so nested `.map` / `.select` blocks compose safely
      var prev_map_out = active_map_out_var;
      var prev_map_is_arr = active_map_is_vala_array;
      var prev_sel_out = active_select_out_var;
      var prev_break_var = active_loop_break_var;

      active_map_out_var = out_var;
      active_map_is_vala_array = is_vala_arr;
      active_select_out_var = null;
      active_loop_break_var = out_var;

      emit_pre_stmt(@"foreach (var $item_var in $rcode) {");

      var stmts = call.iterator_block.statements;

      for (int i = 0; i < stmts.size; i++) {
        var s = stmts.get(i);
        bool is_last = (i == stmts.size - 1);

        if (is_last && s is Ir.ExprStmt) {
          var saved_pre = pre_stmts;
          pre_stmts = new Gee.ArrayList<string> ();

          var expr_code = emit_expr(((Ir.ExprStmt) s).expr);

          var inner_pre = pre_stmts;
          pre_stmts = saved_pre;

          foreach (var line in inner_pre) emit_pre_stmt("    " + line);

          if (expr_code.strip().length > 0) {
            emit_pre_stmt(is_vala_arr ? @"    $out_var += $expr_code;" : @"    $out_var.add ($expr_code);");
          }
        }
        else {
          emit_stmt_into_pre_stmts(s, 1);
        }
      }

      emit_pre_stmt("}");

      active_map_out_var = prev_map_out;
      active_map_is_vala_array = prev_map_is_arr;
      active_select_out_var = prev_sel_out;
      active_loop_break_var = prev_break_var;

      return out_var;
    }

    internal string emit_select_loop (Ir.CallExpr call, string rcode) {
      var item_var = call.block_params.size > 0 ? call.block_params.get(0) : "_item";
      var out_var = @"_sel_$(temp_counter++)";
      item_var = escape_vala_ident(item_var);
      bool is_vala_arr = (call.inferred_type.kind == TypeKind.VALA_ARRAY);

      if (is_vala_arr) {
        var elem_type = call.inferred_type.type_args.size > 0
                        ? call.inferred_type.type_args.get(0).to_vala_type()
                        : "RbValue";
        emit_pre_stmt(@"$elem_type[] $out_var = {};");
      }
      else {
        var list_type = call.inferred_type.to_vala_type();
        emit_pre_stmt(@"var $out_var = new $list_type ();");
      }

      // Save outer loop context so nested `.select` / `.map` blocks compose safely
      var prev_sel_out = active_select_out_var;
      var prev_sel_item = active_select_item_var;
      var prev_sel_is_arr = active_select_is_vala_array;
      var prev_map_out = active_map_out_var;
      var prev_break_var = active_loop_break_var;

      active_select_out_var = out_var;
      active_select_item_var = item_var;
      active_select_is_vala_array = is_vala_arr;
      active_map_out_var = null;
      active_loop_break_var = out_var;

      emit_pre_stmt(@"foreach (var $item_var in $rcode) {");

      var stmts = call.iterator_block.statements;

      for (int i = 0; i < stmts.size; i++) {
        var s = stmts.get(i);
        bool is_last = (i == stmts.size - 1);

        if (is_last && s is Ir.ExprStmt) {
          var saved_pre = pre_stmts;
          pre_stmts = new Gee.ArrayList<string> ();

          var pred_code = emit_truthy_condition(((Ir.ExprStmt) s).expr);

          var inner_pre = pre_stmts;
          pre_stmts = saved_pre;

          foreach (var line in inner_pre) emit_pre_stmt("    " + line);

          emit_pre_stmt(@"    if ($pred_code) {");
          emit_pre_stmt(is_vala_arr ? @"        $out_var += $item_var;" : @"        $out_var.add ($item_var);");
          emit_pre_stmt("    }");
        }
        else {
          emit_stmt_into_pre_stmts(s, 1);
        }
      }

      emit_pre_stmt("}");

      active_select_out_var = prev_sel_out;
      active_select_item_var = prev_sel_item;
      active_select_is_vala_array = prev_sel_is_arr;
      active_map_out_var = prev_map_out;
      active_loop_break_var = prev_break_var;

      return out_var;
    }

    private void flush_pre_stmts_indented (string extra_indent) {
      if (pre_stmts.size == 0) return;
      var pending = new Gee.ArrayList<string> ();
      pending.add_all(pre_stmts);
      pre_stmts.clear();

      foreach (var line in pending) {
        emit_pre_stmt(extra_indent + line);
      }
    }

    // Renders a single non-tail statement inside a .map / .select block
    private string render_stmt_inline (Ir.Stmt stmt) {
      if (stmt is Ir.AssignStmt) {
        var a = (Ir.AssignStmt) stmt;
        var val_code = emit_expr(a.value);
        var target_name = escape_vala_ident(a.target_name);

        if (a.target_kind == Ir.AssignTargetKind.LOCAL) {
          return a.is_first_declaration
                 ? @"var $(target_name) = $val_code;"
                 : @"$(target_name) = $val_code;";
        }
        return @"$(format_target_var (a.target_kind, a.target_name)) = $val_code;";
      }

      if (stmt is Ir.ExprStmt) {
        var es = (Ir.ExprStmt) stmt;
        var code = emit_expr(es.expr);

        if (es.expr is Ir.OrAssignExpr || es.expr is Ir.CompoundAssignExpr) return "";
        code = escape_vala_ident(code);
        return @"$code;";
      }
      return "";
    }

    private void emit_each_loop(Ir.CallExpr call) {
      if (call.receiver == null || call.iterator_block == null)
        return;
      var item_var = call.block_params.size > 0 ? call.block_params[0] : "_item";
      var collection = emit_expr(call.receiver);

      emit_line(@"foreach (var $item_var in $collection) {");
      indent_level++;

      emit_stmt_list(call.iterator_block.statements);
      indent_level--;
      emit_line("}");
    }

    private void emit_json_builder_value (string builder_var, Ir.Expr val_expr) {
      // Clear any RbValue widening cast added when unifying mixed-type literals
      if (val_expr.cast_to != null && val_expr.cast_to.kind == TypeKind.DYNAMIC) {
        val_expr.cast_to = null;
      }

      if (val_expr is Ir.HashExpr) {
        var sub_h = (Ir.HashExpr) val_expr;
        emit_pre_stmt(@"$builder_var.begin_object ();");
        foreach (var entry in sub_h.entries) {
          emit_pre_stmt(@"$builder_var.set_member_name ($(emit_expr (entry.key)));");
          emit_json_builder_value(builder_var, entry.value);
        }
        emit_pre_stmt(@"$builder_var.end_object ();");
        return;
      }

      if (val_expr is Ir.ArrayExpr) {
        var sub_a = (Ir.ArrayExpr) val_expr;
        emit_pre_stmt(@"$builder_var.begin_array ();");
        foreach (var el in sub_a.elements) {
          emit_json_builder_value(builder_var, el);
        }
        emit_pre_stmt(@"$builder_var.end_array ();");
        return;
      }

      var vk = val_expr.inferred_type.kind;
      var vcode = emit_expr(val_expr);

      if (vk == TypeKind.NIL) {
        emit_pre_stmt(@"$builder_var.add_null_value ();");
      } else if (vk == TypeKind.INT) {
        emit_pre_stmt(@"$builder_var.add_int_value ($vcode);");
      } else if (vk == TypeKind.FLOAT) {
        emit_pre_stmt(@"$builder_var.add_double_value ($vcode);");
      } else if (vk == TypeKind.BOOL) {
        emit_pre_stmt(@"$builder_var.add_boolean_value ($vcode);");
      } else if (vk == TypeKind.STRING) {
        emit_pre_stmt(@"$builder_var.add_string_value ($(emit_as_string (val_expr)));");
      } else if (vk == TypeKind.DYNAMIC) {
        var tmp = @"_jv_$(temp_counter++)";
        emit_pre_stmt(@"var $tmp = $vcode;");
        emit_pre_stmt(@"if ($tmp == null) $builder_var.add_null_value ();");
        emit_pre_stmt(@"else if ($tmp.is_int ()) $builder_var.add_int_value ($tmp.to_i ());");
        emit_pre_stmt(@"else if ($tmp.is_float ()) $builder_var.add_double_value ($tmp.to_f ());");
        emit_pre_stmt(@"else if ($tmp.is_bool ()) $builder_var.add_boolean_value ($tmp.to_b ());");
        emit_pre_stmt(@"else $builder_var.add_string_value ($tmp.to_s ());");
      } else {
        emit_pre_stmt(@"$builder_var.add_string_value ($(emit_as_string (val_expr)));");
      }
    }

    internal string emit_inline_hash_to_json (Ir.HashExpr hash) {
      var b = @"jb$(temp_counter++)";
      emit_pre_stmt(@"var $b = new Json.Builder ();");
      emit_pre_stmt(@"$b.begin_object ();");
      foreach (var entry in hash.entries) {
        emit_pre_stmt(@"$b.set_member_name ($(emit_expr (entry.key)));");
        emit_json_builder_value(b, entry.value);
      }
      emit_pre_stmt(@"$b.end_object ();");
      return @"Json.to_string ($b.get_root (), false)";
    }

    internal string emit_inline_array_to_json (Ir.ArrayExpr arr) {
      var b = @"jb$(temp_counter++)";
      emit_pre_stmt(@"var $b = new Json.Builder ();");
      emit_pre_stmt(@"$b.begin_array ();");
      foreach (var el in arr.elements) {
        emit_json_builder_value(b, el);
      }
      emit_pre_stmt(@"$b.end_array ();");
      return @"Json.to_string ($b.get_root (), false)";
    }

    internal string emit_as_string (Ir.Expr expr) {
      var code = emit_expr(expr);
      switch (expr.inferred_type.kind) {
      case TypeKind.STRING
        : return expr.inferred_type.is_nullable ? @"($code ?? \"nil\")" : code;

      case TypeKind.INT
        : case TypeKind.FLOAT
        : case TypeKind.BOOL:
        return @"($code).to_string ()";

      case TypeKind.DYNAMIC: {
        var tmp = @"_dyn_$(temp_counter++)";
        emit_pre_stmt(@"var $tmp = $code;");
        return @"($tmp != null ? @\"$$$tmp\" : \"nil\")";
      }


      case TypeKind.UNKNOWN: {
        var tmp = @"_unk_$(temp_counter++)";
        emit_pre_stmt(@"var $tmp = $code;");
        return @"($tmp != null ? @\"$$$tmp\" : \"nil\")";
      }

      default:
        if (expr.inferred_type.class_name == "GLib.Error") {
          return expr.inferred_type.is_nullable ? @"($code != null ? ($code).message : \"nil\")" : @"($code).message";
        }
        return expr.inferred_type.is_nullable ? @"($code != null ? ($code).to_string () : \"nil\")" : @"($code).to_string ()";
      }
    }


    private string apply_cast (string code, RbType from, RbType to) {
      if (from.kind == to.kind && from.is_nullable == to.is_nullable && from.class_name == to.class_name) {
        return code;
      }

      // `null` is directly assignable to any nullable Vala type without a cast
      if (from.kind == TypeKind.NIL && to.is_nullable) {
        return code;
      }

      // Boxing into RbValue
      if (to.kind == TypeKind.DYNAMIC && from.kind != TypeKind.DYNAMIC) {
        if (from.kind == TypeKind.NIL) return "RbValue.NIL";
        if (from.kind == TypeKind.STRING) return @"new RbValue.from_string ($code)";
        if (from.kind == TypeKind.INT || from.kind == TypeKind.CINT) return @"new RbValue.from_int ($code)";
        if (from.kind == TypeKind.FLOAT) return @"new RbValue.from_float ($code)";
        if (from.kind == TypeKind.BOOL) return @"RbValue.of_bool ($code)";
        if (is_fundamental_instance(from)) return @"new RbValue.from_instance ($code)";
        return @"new RbValue.from_object ($code)";
      }


      // Unboxing from RbValue
      if (from.kind == TypeKind.DYNAMIC) {
        if (to.kind == TypeKind.INT)    return @"$code.to_i ()";

        if (to.kind == TypeKind.FLOAT)  return @"$code.to_f ()";

        if (to.kind == TypeKind.STRING) return @"$code.to_s ()";

        if (to.kind == TypeKind.BOOL)   return @"RbValue.is_truthy ($code)";

        if (to.kind == TypeKind.CLASS && to.class_name != null) {
          if (is_fundamental_instance(to)) {
            return @"($code != null ? ($code.as_instance () as $(to.class_name)) : null)";
          }
          return @"($code != null ? ($code.as_object () as $(to.class_name)) : null)";
        }
      }

      // Truthiness conversion to bool
      if (to.kind == TypeKind.BOOL) {
        if (from.kind == TypeKind.STRING || from.kind == TypeKind.CLASS || from.is_nullable) {
          return @"($code != null)";
        }

        if (from.kind == TypeKind.INT || from.kind == TypeKind.FLOAT) {
          return @"($code != 0)";
        }
      }

      // Bridging Gee.ArrayList<T> -> native Vala T[]
      if (from.kind == TypeKind.ARRAY && to.kind == TypeKind.VALA_ARRAY) {
        return @"$code.to_array ()";
      }

      // Vala forbids `unowned` inside cast expressions `((unowned T) x)` -> strip `is_unowned`
      var cast_type = to.copy();
      cast_type.is_unowned = false;
      return @"(($(cast_type.to_vala_type ())) ($code))";

    }


    internal string emit_arg_list (Gee.List<Ir.Expr> args) {
      var sb_args = new StringBuilder();

      for (int i = 0; i < args.size; i++) {
        if (i > 0) sb_args.append(", ");
        var arg = args.get(i);
        var code = emit_expr(arg);

        if (code=="ARGV") code = "RubyRuntime._argv_";


        if (arg.pass_direction == Ir.ParamDirection.REF) {
          bool needs_unowned_shim = (arg.expected_param_type != null && arg.expected_param_type.is_unowned);

          if (arg is Ir.VarRefExpr && !needs_unowned_shim) {
            sb_args.append(@"ref $code");
          }
          else {
            var t = arg.expected_param_type != null ? arg.expected_param_type.to_vala_type () : "var";

            var tmp = @"_ref_$(temp_counter++)";
            emit_pre_stmt(@"$t $tmp = $code;");
            sb_args.append(@"ref $tmp");

            if (arg is Ir.VarRefExpr) {
              // Note: if you want mutations to `argv` reflected back in `ARGV` after Gtk.init strips --gtk-* flags:
              // `ARGV = _ref_0;` can be emitted after the statement if needed!
            }
          }


        }
        else if (arg.pass_direction == Ir.ParamDirection.OUT) {
          if (arg is Ir.VarRefExpr) {
            sb_args.append(@"out $(emit_expr_unwrapped (arg))");
          }

          else {
            var t = arg.expected_param_type != null ? arg.expected_param_type.to_vala_type () : "var";

            var tmp = @"_out_$(temp_counter++)";
            emit_pre_stmt(@"$t $tmp;");
            sb_args.append(@"out $tmp");
          }
        }
        else {
          sb_args.append(code);
        }
      }
      return sb_args.str;
    }

    internal void emit_line(string text) {
      if (text.length == 0) {
        sb.append("\n");

        return;
      }

      for (int i = 0; i < indent_level; i++)
        sb.append("    ");

      sb.append(text);
      sb.append("\n");
    }

  }
}
