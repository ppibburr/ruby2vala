namespace Ruby2Vala.Parser {

  public class PrismLoader : Object {
    private unowned Prism.Parser parser;
    private unowned uint8[] source;
    private GLib.GenericArray<Prism.CommentItem> comments;
    private int comment_cursor = 0;
    internal string? file_namespace = null;
    private Ir.Program? current_prog = null;

    private string current_file_path = "<eval>";

    private int node_line (Prism.Node? node) {
      if (node == null || this.source == null) return 0;
      size_t offset = (size_t) (node.location.start - (uint8*) this.source);
      if (offset > this.source.length) offset = this.source.length;
      int line = 1;
      for (size_t i = 0; i < offset; i++) {
        if (this.source[i] == '\n') line++;
      }
      return line;
    }


    public Ir.Program parse_source(string ruby_code, string file_path = "<eval>") throws Error {
      this.file_namespace = null;
      this.source = ruby_code.data;
      var p = new Prism.Parser(this.source);
      this.parser = p;

      unowned Prism.Node root = p.parse();

      if (Prism.Bridge.has_errors(p)) {
        var errs = Prism.Bridge.collect_errors(p, this.source);
        var sb = new StringBuilder();

        for (uint i = 0; i < errs.length; i++) {
          sb.append(@"$file_path:$(errs[i])\n");
        }
        throw new GLib.IOError.INVALID_DATA(sb.str.strip());
      }

      this.comments = Prism.Bridge.collect_comments(p, this.source);
      this.comment_cursor = 0;

      var program = new Ir.Program();
      this.current_file_path = file_path;
      program.file_path = file_path;
      unowned Prism.NodeList stmts = Prism.Bridge.program_statements(root);

      for (size_t i = 0; i < stmts.size; i++) {
        unowned Prism.Node node = stmts.get(i);
        var meta = consume_leading_yard(node, program);

        // Check if the first comment block sets a file-wide `# @namespace Foo`
        if (i == 0 && meta.namespace_name != null) {
          file_namespace = meta.namespace_name;
        }


        if (Prism.Bridge.string_is_heredoc(node)) {
          if (meta.method_decl_name != null) {
            program.top_level_methods.add(build_extern_method(meta));
          }

          program.top_level_inline_vala.add(Prism.Bridge.string_unescaped(node));
          continue;
        }

       if (node.type == Prism.NodeType.CONSTANT_WRITE_NODE) {
         var struct_cls = try_lower_struct_new(node, meta, program);
         if (struct_cls != null) {
           program.classes.add(struct_cls);
           continue;
         }
       }


        if (node.type == Prism.NodeType.CLASS_NODE) {
          program.classes.add(lower_class(node, meta,program));
        }
        else if (node.type == Prism.NodeType.DEF_NODE) {
          var gm = lower_method(node, meta);
          gm.namespace_name = meta.namespace_name ?? file_namespace;
          program.top_level_methods.add(gm);

        }
        else if (node.type == Prism.NodeType.MODULE_NODE) {
          program.classes.add(lower_module(node, meta, program));
        }
        else if (node.type == Prism.NodeType.SINGLETON_CLASS_NODE) {
           unowned Prism.Node? sexpr = Prism.Bridge.singleton_class_expression(node);
           string? target_cls_name = (sexpr != null) ? Prism.Bridge.slice(sexpr.location) : null;
           Ir.ClassDecl? target_cls = null;
           if (target_cls_name != null) {
             foreach (var c in program.classes) {
               if (c.name == target_cls_name || c.name == target_cls_name.replace("::", ".")) {
                 target_cls = c;
                 break;
               }
             }
           }
           unowned Prism.Node? sbody = Prism.Bridge.singleton_class_body(node);
           if (target_cls != null && sbody != null && sbody.type == Prism.NodeType.STATEMENTS_NODE) {
             unowned Prism.NodeList sstmts = Prism.Bridge.statements_body(sbody);
             for (size_t si = 0; si < sstmts.size; si++) {
               unowned Prism.Node schild = sstmts.get(si);
               var smeta = consume_leading_yard(schild, program, target_cls);
               if (schild.type == Prism.NodeType.DEF_NODE) {
                 var sm = lower_method(schild, smeta);
                 sm.is_static = true;
                 target_cls.methods.add(sm);
               }
             }
           }
         }

        else {
          var stmt = lower_stmt(node, meta);

          if (stmt != null && !try_handle_directive(program, stmt)) {
            program.main_stmts.add(stmt);
          }
        }
      }
      
      flush_standalone_yard((size_t) this.source.length, program);
      
      return program;
    }
    
    private Ir.ClassDecl? try_lower_struct_new (Prism.Node node, YardMeta meta, Ir.Program program) {
      unowned Prism.Node? val = Prism.Bridge.const_write_value(node);
      if (val == null || val.type != Prism.NodeType.CALL_NODE) return null;
      if (Prism.Bridge.call_name(parser, val) != "new") return null;
      unowned Prism.Node? recv = Prism.Bridge.call_receiver(val);
      if (recv == null || recv.type != Prism.NodeType.CONSTANT_READ_NODE) return null;
      if (Prism.Bridge.var_read_name(parser, recv) != "Struct") return null;

      var cls = new Ir.ClassDecl();
      cls.name = Prism.Bridge.const_write_name(parser, node);
      cls.is_struct = true;
      cls.namespace_name = meta.namespace_name ?? file_namespace;

            var member_names = new Gee.ArrayList<string> ();
      var member_defaults = new Gee.ArrayList<Ir.Expr?> ();
      unowned Prism.NodeList? alist = Prism.Bridge.call_arguments(val);
      if (alist != null) {
        for (size_t i = 0; i < alist.size; i++) {
          unowned Prism.Node arg = alist.get(i);
          if (arg.type == Prism.NodeType.SYMBOL_NODE) {
            var mname = Prism.Bridge.symbol_name(parser, arg);
            member_names.add(mname);
            member_defaults.add(null);

            RbType mtype = meta.fields.has_key(mname)
                           ? meta.fields[mname]
                           : (meta.params.has_key(mname) ? meta.params[mname] : RbType.unknown());

            var prop = new Ir.PropertyDecl();
            prop.name = mname;
            prop.rb_type = mtype;
            prop.has_getter = true;
            prop.has_setter = true;
            cls.properties.add(prop);

            var fld = new Ir.FieldDecl();
            fld.name = mname;
            fld.rb_type = mtype;
            cls.fields.add(fld);
          } else if (arg.type == Prism.NodeType.KEYWORD_HASH_NODE) {
            unowned Prism.NodeList? klist = Prism.Bridge.keyword_hash_elements(arg);
            if (klist != null) {
              for (size_t ki = 0; ki < klist.size; ki++) {
                unowned Prism.Node assoc = klist.get(ki);
                if (assoc.type != Prism.NodeType.ASSOC_NODE) continue;
                unowned Prism.Node? k = Prism.Bridge.assoc_key(assoc);
                unowned Prism.Node? v = Prism.Bridge.assoc_value(assoc);
                if (k == null || v == null) continue;
                var mname = Prism.Bridge.slice(k.location).strip();
                if (mname.has_suffix(":")) mname = mname.substring(0, mname.length - 1);
                if (mname.has_prefix(":")) mname = mname.substring(1);
                var def_expr = lower_expr(v);

                member_names.add(mname);
                member_defaults.add(def_expr);

                RbType mtype = meta.fields.has_key(mname)
                               ? meta.fields[mname]
                               : (meta.params.has_key(mname)
                                  ? meta.params[mname]
                                  : (def_expr.inferred_type.kind != TypeKind.UNKNOWN ? def_expr.inferred_type.copy() : RbType.unknown()));

                var prop = new Ir.PropertyDecl();
                prop.name = mname;
                prop.rb_type = mtype;
                prop.has_getter = true;
                prop.has_setter = true;
                cls.properties.add(prop);

                var fld = new Ir.FieldDecl();
                fld.name = mname;
                fld.rb_type = mtype;
                cls.fields.add(fld);
              }
            }
          }
        }
      }

      // Synthesize positional constructor `Foo (T0 a, T1 b = default_val)`
      if (member_names.size > 0) {
        var ctor = new Ir.MethodDecl();
        ctor.name = "initialize";
        ctor.is_constructor = true;
        ctor.body = new Ir.Block();
        for (int i = 0; i < member_names.size; i++) {
          var mname = member_names.get(i);
          var mtype = cls.fields.get(i).rb_type;
          var mdef = member_defaults.get(i);
          var p = new Ir.ParamDecl();
          p.name = mname;
          p.rb_type = mtype;
          p.is_explicit = (mtype.kind != TypeKind.UNKNOWN);
          if (mdef != null) {
            p.default_value = mdef;
          }
          ctor.params.add(p);

          var assign = new Ir.AssignStmt();
          assign.target_kind = Ir.AssignTargetKind.IVAR;
          assign.target_name = "@" + mname;
          assign.value = new Ir.VarRefExpr() { name = mname, kind = Ir.AssignTargetKind.LOCAL, inferred_type = mtype };
          ctor.body.statements.add(assign);
        }
        cls.methods.add(ctor);
      }

/*
      // Synthesize positional constructor `Foo (T0 a = default, T1 b = default)`
      if (member_names.size > 0) {
        var ctor = new Ir.MethodDecl();
        ctor.name = "initialize";
        ctor.is_constructor = true;
        ctor.body = new Ir.Block();
        for (int i = 0; i < member_names.size; i++) {
          var mname = member_names.get(i);
          var mtype = cls.fields.get(i).rb_type;
          var p = new Ir.ParamDecl();
          p.name = mname;
          p.rb_type = mtype;
          p.is_explicit = true;
          p.default_value = new Ir.LiteralExpr(mtype, "default");
          ctor.params.add(p);

          var assign = new Ir.AssignStmt();
          assign.target_kind = Ir.AssignTargetKind.IVAR;
          assign.target_name = "@" + mname;
          assign.value = new Ir.VarRefExpr() { name = mname, kind = Ir.AssignTargetKind.LOCAL, inferred_type = mtype };
          ctor.body.statements.add(assign);
        }
        cls.methods.add(ctor);
      }
*/
      // Lower optional `do ... end` block methods into the struct
      unowned Prism.Node? blk = Prism.Bridge.call_block(val);
      if (blk != null && blk.type == Prism.NodeType.BLOCK_NODE) {
        unowned Prism.Node? bbody = Prism.Bridge.block_body(blk);
        if (bbody != null && bbody.type == Prism.NodeType.STATEMENTS_NODE) {
          unowned Prism.NodeList stmts = Prism.Bridge.statements_body(bbody);
          for (size_t i = 0; i < stmts.size; i++) {
            unowned Prism.Node child = stmts.get(i);
            var child_meta = consume_leading_yard(child, program, cls);
            if (child.type == Prism.NodeType.DEF_NODE) {
              var m = lower_method(child, child_meta);
              m.is_virtual = false;
              cls.methods.add(m);
            }
          }
        }
      }

      return cls;
    }

    

    internal Ir.ClassDecl lower_module (Prism.Node node, YardMeta meta, Ir.Program? program=null) {
      var mod = new Ir.ClassDecl();
      mod.name = Prism.Bridge.module_name(parser, node);
      mod.is_interface = true;
      mod.is_external = meta.is_extern;

      //mod.is_gobject = true;   // Vala interfaces require GLib.Object prerequisite
      mod.namespace_name = meta.namespace_name ?? file_namespace;
      mod.generic_params.add_all(meta.generic_params);
      
      // @pre-req on module (interface)
      foreach (var prereq in meta.prerequisites) {
        if (!mod.interfaces.contains(prereq)) {
          mod.interfaces.add(prereq);
        }
      }

      unowned Prism.Node? body = Prism.Bridge.module_body(node);

      if (body != null && body.type == Prism.NodeType.STATEMENTS_NODE) {
        unowned Prism.NodeList stmts = Prism.Bridge.statements_body(body);

        for (size_t i = 0; i < stmts.size; i++) {
          unowned Prism.Node child = stmts.get(i);
          var child_meta = consume_leading_yard(child, program, mod);

          if (child.type == Prism.NodeType.STRING_NODE && Prism.Bridge.string_is_heredoc(child)) {
            if (child_meta.method_decl_name != null) {
              mod.methods.add(build_extern_method(child_meta));
            }
            mod.inline_vala_blocks.add(Prism.Bridge.string_unescaped(child));
            continue;
          }

          if (child.type == Prism.NodeType.DEF_NODE) {
            var m = lower_method(child, child_meta);

            // Empty body or `# @abstract` inside a module becomes an interface contract method
            if (child_meta.is_abstract || m.body == null || m.body.statements.size == 0) {
              m.is_abstract = true;
            }
            mod.methods.add(m);
          }
          else if (child.type == Prism.NodeType.CALL_NODE) {
            handle_class_macro(mod, child, child_meta);
          }
        }
      }
      
      flush_standalone_yard((size_t) (node.location.end - (uint8*) this.source), program, mod);
      
      return mod;
    }

    internal Ir.Expr lower_interp_parts (Prism.NodeList parts) {
      //case Prism.NodeType.INTERPOLATED_STRING_NODE: {
      var interp = new Ir.InterpolatedStringExpr();
      interp.inferred_type = RbType.string();

      //unowned Prism.NodeList parts = Prism.Bridge.interpolated_string_parts (parts);
      for (size_t i = 0; i < parts.size; i++) {
        unowned Prism.Node part = parts.get(i);

        if (part.type == Prism.NodeType.STRING_NODE) {
          var raw = Prism.Bridge.string_unescaped(part).replace("\\", "\\\\").replace("\"", "\\\"").replace("\n", "\\n");
          interp.parts.add(new Ir.LiteralExpr(RbType.string(), @"\"$raw\""));
        }
        else if (part.type == Prism.NodeType.EMBEDDED_STATEMENTS_NODE) {
          unowned Prism.Node? stmts_node = Prism.Bridge.embedded_statements(part);

          if (stmts_node != null) {
            unowned Prism.NodeList stmts = Prism.Bridge.statements_body(stmts_node);

            if (stmts.size > 0) {
              interp.parts.add(lower_expr(stmts.get(stmts.size - 1)));
            }
          }
        }
      }
      return interp;
      //}
    }

    // Intercepts top-level `package "json-glib-1.0"` and `require "./foo"`
    private bool try_handle_directive(Ir.Program program, Ir.Stmt stmt) {
      var es = stmt as Ir.ExprStmt;

      if (es == null)
        return false;
      var call = es.expr as Ir.CallExpr;

      if (call == null || call.receiver != null || call.args.size != 1)
        return false;

      var lit = call.args.get(0) as Ir.LiteralExpr;

      if (lit == null || lit.inferred_type.kind != TypeKind.STRING)
        return false;

      var val = lit.raw_value;

      if (val.length >= 2 && val.has_prefix("\"") && val.has_suffix("\"")) {
        val = val.substring(1, val.length - 2);
      }

      if (call.method_name == "package") {
        program.packages.add(val);
        return true;
      }

      if (call.method_name == "require" || call.method_name == "require_relative") {
        program.requires.add(val);
        return true;
      }


      return false;
    }

    private YardMeta consume_leading_yard (Prism.Node node, Ir.Program? program = null, Ir.ClassDecl? owner_cls = null) {
      size_t node_start = (size_t) (node.location.start - (uint8*) this.source);
      var doc_lines = new Gee.ArrayList<string> ();
      size_t prev_end = 0;

      while (comment_cursor < comments.length) {
        unowned var c = comments[(uint) comment_cursor];

        if (c.end_offset > node_start) break;

        if (doc_lines.size == 0 || is_adjacent_comment_gap(prev_end, c.start_offset)) {
          doc_lines.add(c.text);
        }
        else {
          if (program != null) {
            emit_standalone_meta(YardMeta.parse_comments(doc_lines), program, owner_cls);
          }
          doc_lines.clear();
          doc_lines.add(c.text);
        }
        prev_end = c.end_offset;
        comment_cursor++;
      }

      if (doc_lines.size == 0) return new YardMeta();

      var meta = YardMeta.parse_comments(doc_lines);
      bool is_decl_node = (node.type == Prism.NodeType.CLASS_NODE ||
                           node.type == Prism.NodeType.MODULE_NODE ||
                           node.type == Prism.NodeType.DEF_NODE ||
                           Prism.Bridge.string_is_heredoc(node));
      if (!is_decl_node && program != null && is_standalone_yard(meta)) {
        emit_standalone_meta(meta, program, owner_cls);
        return new YardMeta();
      }
      return meta;
    }

    private void flush_standalone_yard (size_t limit_offset, Ir.Program? program = null, Ir.ClassDecl? owner_cls = null) {
      if (program == null) return;
      var doc_lines = new Gee.ArrayList<string> ();
      size_t prev_end = 0;


      while (comment_cursor < comments.length) {
        unowned var c = comments[(uint) comment_cursor];
        if (c.end_offset > limit_offset) break;

        if (doc_lines.size == 0 || is_adjacent_comment_gap(prev_end, c.start_offset)) {
          doc_lines.add(c.text);
        } else {
          emit_standalone_meta(YardMeta.parse_comments(doc_lines), program, owner_cls);
          doc_lines.clear();
          doc_lines.add(c.text);
        }
        prev_end = c.end_offset;
        comment_cursor++;
      }

      if (doc_lines.size > 0) {
        emit_standalone_meta(YardMeta.parse_comments(doc_lines), program, owner_cls);
      }
    }

    private static bool is_standalone_yard (YardMeta m) {
      return (m.is_delegate && m.delegate_name != null) ||
             (m.method_decl_name != null) ||
             (m.class_decl_name != null) ||
             (m.iface_decl_name != null) ||
             (m.struct_decl_name != null);
    }

    private void emit_standalone_meta (YardMeta m, Ir.Program program, Ir.ClassDecl? owner_cls) {
      if (!is_standalone_yard(m)) return;

      if (m.is_delegate && m.delegate_name != null) {
        var dm = build_extern_method(m);
        dm.name = m.delegate_name;
        dm.delegate_type_name = m.delegate_name;
        dm.is_delegate = true;
        dm.is_external = m.is_extern;
        dm.return_type = m.return_type ?? new RbType(TypeKind.VOID);
        dm.return_explicit = (m.return_type != null);
        dm.namespace_name = m.namespace_name ?? file_namespace;
        program.top_level_methods.add(dm);
      
        if (dm.namespace_name != null && dm.namespace_name.length > 0 && !dm.name.contains(".")) {
          var qdm = build_extern_method(m);
          qdm.name = @"$(dm.namespace_name).$(dm.name)";
          qdm.delegate_type_name = qdm.name;
          qdm.is_delegate = true;
          qdm.is_external = true;
          qdm.return_type = dm.return_type;
          qdm.return_explicit = dm.return_explicit;
          qdm.namespace_name = dm.namespace_name;
          program.top_level_methods.add(qdm);
        }
      }
     
      else if (m.method_decl_name != null) {
        var em = build_extern_method(m);
        em.is_external = true;
        em.return_type = m.return_type ?? new RbType(TypeKind.VOID);
        em.return_explicit = (m.return_type != null);
        em.namespace_name = m.namespace_name ?? file_namespace;
      
        if (owner_cls != null) owner_cls.methods.add(em);
        else program.top_level_methods.add(em);
      } 
      
      else if (m.class_decl_name != null || m.iface_decl_name != null || m.struct_decl_name != null) {
        var ec = new Ir.ClassDecl(); // the one that gets used later?
        ec.is_external = true;
        ec.namespace_name = m.namespace_name ?? file_namespace;
        ec.super_class = m.parent_name;
        ec.generic_params.add_all(m.generic_params);
      
        if (m.iface_decl_name != null) {
               ec.name = m.iface_decl_name.replace("::", ".");
               ec.is_interface = true;
               ec.interfaces.add_all(m.prerequisites);
         } else if (m.struct_decl_name != null) {
           ec.name = m.struct_decl_name.replace("::", ".");
           ec.is_struct = true;
         } else {
           ec.name = m.class_decl_name.replace("::", ".");
         }
        

        foreach (var inc in m.included_names) {
          if (!ec.interfaces.contains(inc)) ec.interfaces.add(inc);
        }
      
        foreach (var entry in m.fields.entries) {
          var f = new Ir.FieldDecl();
          f.name = entry.key;
          f.rb_type = entry.value;
          ec.fields.add(f);
        }
        program.classes.add(ec);
      }
    }

    private bool is_adjacent_comment_gap (size_t start, size_t end) {
      int newlines = 0;
      for (size_t i = start; i < end && i < (size_t) this.source.length; i++) {
        char ch = (char) this.source[i];
        if (ch == '\n') {
          newlines++;
          if (newlines > 1) return false;
        } else if (ch != ' ' && ch != '\t' && ch != '\r') {
          return false;
        }
      }
      return true;
    }


    private bool is_only_whitespace(size_t from, size_t to) {
      for (size_t i = from; i < to; i++) {
        uint8 ch = source[i];

        if (ch != ' ' && ch != '\t' && ch != '\n' && ch != '\r' && ch != '#') {
          return false;
        }
      }
      return true;
    }

    private bool try_lower_superclass_initializer (Ir.ClassDecl cls, string? raw_sup) throws GLib.Error {
      if (raw_sup == null) return false;
      var trimmed = raw_sup.strip();

            // 1. Implicit Struct: `class Simple < { a: Type, b: default_val }`
      if (trimmed.has_prefix("{") && trimmed.has_suffix("}")) {
        var sub_p = new Prism.Parser(trimmed.data);
        unowned Prism.Node root = sub_p.parse();
        unowned var stmts = Prism.Bridge.program_statements(root);
        if (stmts.size > 0 && stmts.get(0).type == Prism.NodeType.HASH_NODE) {
          cls.is_struct = true;
          cls.super_class = null;
          cls.is_gobject = false;
          var member_defaults = new Gee.ArrayList<Ir.Expr?> ();
          unowned var prev_parser = this.parser;
          this.parser = sub_p;

          unowned var elems = Prism.Bridge.hash_elements(stmts.get(0));
          for (size_t i = 0; i < elems.size; i++) {
            unowned Prism.Node assoc = elems.get(i);
            if (assoc.type != Prism.NodeType.ASSOC_NODE) continue;
            unowned Prism.Node? k = Prism.Bridge.assoc_key(assoc);
            unowned Prism.Node? v = Prism.Bridge.assoc_value(assoc);
            if (k == null || v == null) continue;
            var fname = Prism.Bridge.slice(k.location).strip();
            if (fname.has_suffix(":")) fname = fname.substring(0, fname.length - 1);
            if (fname.has_prefix(":")) fname = fname.substring(1);

            RbType mtype;
            Ir.Expr? mdef = null;
            bool is_type_node = (v.type == Prism.NodeType.CONSTANT_READ_NODE ||
                                 v.type == Prism.NodeType.CONSTANT_PATH_NODE ||
                                 v.type == Prism.NodeType.CALL_NODE);
            if (is_type_node) {
              var tslice = Prism.Bridge.slice(v.location).strip();
              mtype = YardMeta.parse_type(tslice);
            } else {
              mdef = lower_expr(v);
              mtype = (mdef.inferred_type.kind != TypeKind.UNKNOWN) ? mdef.inferred_type.copy() : RbType.unknown();
            }

            var fld = new Ir.FieldDecl();
            fld.name = fname;
            fld.rb_type = mtype;
            cls.fields.add(fld);

            var prop = new Ir.PropertyDecl();
            prop.name = fname;
            prop.rb_type = mtype;
            prop.has_getter = true;
            prop.has_setter = true;
            cls.properties.add(prop);
            member_defaults.add(mdef);
          }
          this.parser = prev_parser;

          if (cls.fields.size > 0) {
            var ctor = new Ir.MethodDecl();
            ctor.name = "initialize";
            ctor.is_constructor = true;
            ctor.body = new Ir.Block();
            for (int i = 0; i < cls.fields.size; i++) {
              var fd = cls.fields.get(i);
              var mdef = member_defaults.get(i);
              var p = new Ir.ParamDecl();
              p.name = fd.name;
              p.rb_type = fd.rb_type;
              p.is_explicit = (fd.rb_type.kind != TypeKind.UNKNOWN);
              if (mdef != null) p.default_value = mdef;
              ctor.params.add(p);

              var assign = new Ir.AssignStmt();
              assign.target_kind = Ir.AssignTargetKind.IVAR;
              assign.target_name = "@" + fd.name;
              assign.value = new Ir.VarRefExpr() { name = fd.name, kind = Ir.AssignTargetKind.LOCAL, inferred_type = fd.rb_type };
              ctor.body.statements.add(assign);
            }
            cls.methods.add(ctor);
          }
          return true;
        }
      }


      // 2. Superclass Array Initializer: `class Foo < [T, ...]` OR `class FooType < [:one, :two, three_is_four: 4, reserved_to: 9]`
      if (trimmed.has_prefix("[") && trimmed.has_suffix("]")) {
        var sub_p = new Prism.Parser(trimmed.data);
        unowned Prism.Node root = sub_p.parse();
        unowned var stmts = Prism.Bridge.program_statements(root);
        if (stmts.size > 0 && stmts.get(0).type == Prism.NodeType.ARRAY_NODE) {
          unowned var elems = Prism.Bridge.array_elements(stmts.get(0));
          bool all_consts = (elems.size > 0);
          for (size_t i = 0; i < elems.size; i++) {
            if (elems.get(i).type != Prism.NodeType.CONSTANT_READ_NODE) {
              all_consts = false;
              break;
            }
          }

          // 2a. Explicit Generics: `class Foo < [T, U]`
          if (all_consts) {
            cls.super_class = null;
            for (size_t i = 0; i < elems.size; i++) {
              var gname = Prism.Bridge.var_read_name(sub_p, elems.get(i));
              if (!cls.generic_params.contains(gname)) {
                cls.generic_params.add(gname);
              }
            }
            return true;
          }

          // 2b. Implicit Enum: `class FooType < [:one, :two, three_is_four: 4, reserved_to: 9]`
          cls.is_enum = true;
          cls.super_class = null;
          cls.is_gobject = false;
          int64 next_val = 0;
          int reserved_idx = 0;

          unowned var prev_parser = this.parser;
          this.parser = sub_p;

          for (size_t i = 0; i < elems.size; i++) {
            unowned Prism.Node el = elems.get(i);
            if (el.type == Prism.NodeType.SYMBOL_NODE) {
              var sname = Prism.Bridge.slice(el.location).strip();
              if (sname.has_prefix(":")) sname = sname.substring(1);
              var cstmt = new Ir.ConstAssignStmt();
              cstmt.name = sname.up();
              cstmt.value = new Ir.LiteralExpr(RbType.int64(), next_val.to_string());
              cls.constants.add(cstmt);
              next_val++;
            } else if (el.type == Prism.NodeType.KEYWORD_HASH_NODE) {
              unowned Prism.NodeList? klist = Prism.Bridge.keyword_hash_elements(el);
              if (klist != null) {
                for (size_t ki = 0; ki < klist.size; ki++) {
                  unowned Prism.Node assoc = klist.get(ki);
                  if (assoc.type != Prism.NodeType.ASSOC_NODE) continue;
                  unowned Prism.Node? k = Prism.Bridge.assoc_key(assoc);
                  unowned Prism.Node? v = Prism.Bridge.assoc_value(assoc);
                  if (k == null || v == null) continue;
                  var kname = Prism.Bridge.slice(k.location).strip();
                  if (kname.has_suffix(":")) kname = kname.substring(0, kname.length - 1);
                  var vexpr = lower_expr(v);
                  int64? int_v = null;
                  if (vexpr is Ir.LiteralExpr) {
                    int64 parsed = 0;
                    if (int64.try_parse(((Ir.LiteralExpr) vexpr).raw_value, out parsed)) {
                      int_v = parsed;
                    }
                  }

                  if (kname == "reserved_to" && int_v != null) {
                    while (next_val <= int_v) {
                      var rstmt = new Ir.ConstAssignStmt();
                      rstmt.name = @"RESERVED_$(reserved_idx++)";
                      rstmt.value = new Ir.LiteralExpr(RbType.int64(), next_val.to_string());
                      cls.constants.add(rstmt);
                      next_val++;
                    }
                  } else {
                    var cstmt = new Ir.ConstAssignStmt();
                    cstmt.name = kname.up();
                    cstmt.value = vexpr;
                    cls.constants.add(cstmt);
                    if (int_v != null) {
                      next_val = int_v + 1;
                    } else {
                      next_val++;
                    }
                  }
                }
              }
            }
          }

          this.parser = prev_parser;
          return true;
        }
      }

      return false;
    }


    private Ir.ClassDecl lower_class(Prism.Node node, YardMeta meta, Ir.Program? program=null) throws GLib.Error {
      var cls = new Ir.ClassDecl();
      var raw_sup = Prism.Bridge.class_superclass(parser, node);
      cls.super_class = raw_sup != null ? raw_sup.replace ("::", ".") : null;

      cls.name = Prism.Bridge.class_name(parser, node);
      cls.line = node_line(node);
      cls.source_file = this.current_file_path;

      cls.namespace_name = meta.namespace_name ?? file_namespace;
      cls.is_gobject = meta.is_gobject;
      cls.generic_params.add_all(meta.generic_params);
      
      bool handled_sup = try_lower_superclass_initializer(cls, raw_sup);
      
      if (!handled_sup) {
        cls.is_struct = meta.is_struct;
        if (cls.is_struct) {
          cls.super_class = null;
          cls.is_gobject = false;
        }
        
        cls.is_enum = meta.is_enum;
        if (cls.is_enum) {
          cls.is_gobject = false;
          if (cls.super_class != null) {
            throw new GLib.IOError.INVALID_DATA(@"$(current_file_path):$(cls.line): error: @enum class '$(cls.name)' cannot inherit from '$(cls.super_class)'");
          }
        }
      } 

      cls.is_external = meta.is_extern;
      if (meta.parent_name != null) cls.super_class = meta.parent_name;
      foreach (var inc in meta.included_names) {
        if (!cls.interfaces.contains(inc)) cls.interfaces.add(inc);
      }
      foreach (var entry in meta.fields.entries) {
        var f = new Ir.FieldDecl();
        f.name = entry.key;
        f.rb_type = entry.value;
        cls.fields.add(f);
      }

      
      unowned Prism.Node? body = Prism.Bridge.class_body(node);

      if (body != null && body.type == Prism.NodeType.STATEMENTS_NODE) {
        unowned Prism.NodeList stmts = Prism.Bridge.statements_body(body);

        for (size_t i = 0; i < stmts.size; i++) {
          unowned Prism.Node child = stmts.get(i);
          var child_meta = consume_leading_yard(child, program,cls);

       if (child.type == Prism.NodeType.STRING_NODE && Prism.Bridge.string_is_heredoc(child)) {
         if (child_meta.method_decl_name != null) {
           cls.methods.add(build_extern_method(child_meta));
         }
         cls.inline_vala_blocks.add(Prism.Bridge.string_unescaped(child));
         continue;
       }
       if (child.type == Prism.NodeType.INTERPOLATED_STRING_NODE) {
         unowned Prism.NodeList parts = Prism.Bridge.interpolated_string_parts(child);
         var sb = new GLib.StringBuilder();
         bool all_static = true;
         for (size_t pi = 0; pi < parts.size; pi++) {
           unowned Prism.Node part = parts.get(pi);
           if (part.type == Prism.NodeType.STRING_NODE) {
             sb.append(Prism.Bridge.string_unescaped(part));
           } else {
             all_static = false;
             break;
           }
         }
         if (all_static && sb.len > 0) {
           if (child_meta.method_decl_name != null) {
             cls.methods.add(build_extern_method(child_meta));
           }
           cls.inline_vala_blocks.add(sb.str);
           continue;
         }
       }

       if (child.type == Prism.NodeType.SINGLETON_CLASS_NODE) {
         unowned Prism.Node? sbody = Prism.Bridge.singleton_class_body(child);
         if (sbody != null && sbody.type == Prism.NodeType.STATEMENTS_NODE) {
           unowned Prism.NodeList sstmts = Prism.Bridge.statements_body(sbody);
           for (size_t si = 0; si < sstmts.size; si++) {
             unowned Prism.Node schild = sstmts.get(si);
             var smeta = consume_leading_yard(schild, program, cls);
             if (schild.type == Prism.NodeType.DEF_NODE) {
               var sm = lower_method(schild, smeta);
               sm.is_static = true;
               if (sm.name.has_prefix("new_") && sm.name.length > 4 && !smeta.is_extern && smeta.return_type == null) {
                 sm.is_constructor = true;
                 sm.is_static = false;
                 sm.emit_name = sm.name.substring(4);
               }
               cls.methods.add(sm);
             }
           }
         }
         continue;
       }


         if (child.type == Prism.NodeType.DEF_NODE) {
           var def_mname = Prism.Bridge.def_name(parser, child);
           if (cls.is_enum && def_mname == "initialize") {
             throw new GLib.IOError.INVALID_DATA(@"$(current_file_path):$(node_line(child)): error: @enum class '$(cls.name)' cannot define initialize");
           }

           unowned Prism.Node? def_recv = Prism.Bridge.def_receiver(child);
           if (def_mname == "construct") {
             var cm = lower_method(child, child_meta);
             if (def_recv == null) {
               cls.instance_construct_block = cm.body;
             } else if (def_recv.type == Prism.NodeType.SELF_NODE) {
               cls.static_construct_block = cm.body;
             } else {
               cls.class_construct_block = cm.body;
             }
             continue;
           }
           var m = lower_method(child, child_meta);
           if (m.is_static && m.name.has_prefix("new_") && m.name.length > 4 && !child_meta.is_extern && child_meta.return_type == null) {
             m.is_constructor = true;
             m.is_static = false;
             m.emit_name = m.name.substring(4);
           }
           cls.methods.add(m);
         }

          else if (child.type == Prism.NodeType.CALL_NODE) {
            handle_class_macro(cls, child, child_meta);
          }
          
          else if (child.type == Prism.NodeType.CLASS_VARIABLE_WRITE_NODE) {
            if (cls.is_enum) {
              throw new GLib.IOError.INVALID_DATA(@"$(current_file_path):$(node_line(child)): error: @enum class '$(cls.name)' cannot declare class variables");
            }

           var cvar_raw = Prism.Bridge.cvar_write_name(parser, child);
           var val_expr = lower_expr(Prism.Bridge.cvar_write_value(child));
           var fld = new Ir.FieldDecl();
           fld.name = cvar_raw.replace("@@", "_s_");
           fld.is_static = true;
           fld.rb_type = child_meta.var_type ?? val_expr.inferred_type;
           fld.default_value = val_expr;
           cls.fields.add(fld);
         }
         
       else if (child.type == Prism.NodeType.CONSTANT_WRITE_NODE) {
         var cstmt = new Ir.ConstAssignStmt();
         cstmt.name = Prism.Bridge.const_write_name(parser, child);
         cstmt.explicit_type = child_meta.var_type;
         cstmt.value = lower_expr(Prism.Bridge.const_write_value(child));
         cls.constants.add(cstmt);
       }




        }
      }
      
      flush_standalone_yard((size_t) (node.location.end - (uint8*) this.source), program, cls);
      
      return cls;
    }

    // include, attr_XXX
    private void handle_class_macro(Ir.ClassDecl cls, Prism.Node call_node, YardMeta meta) {
      var mname = Prism.Bridge.call_name(parser, call_node);

      if (mname == "include") {
        unowned Prism.NodeList? args = Prism.Bridge.call_arguments(call_node);

        if (args == null) return;

        for (size_t i = 0; i < args.size; i++) {
          var iface_name = flatten_constant_path(args.get(i));

          if (iface_name.length > 0 && !cls.interfaces.contains(iface_name)) {
            cls.interfaces.add(iface_name);
          }
        }
        return;
      }

     if (mname == "construct") {
       unowned Prism.Node? blk = Prism.Bridge.call_block(call_node);
       if (blk != null && blk.type == Prism.NodeType.BLOCK_NODE) {
         var lowered_blk = lower_block(Prism.Bridge.block_body(blk));
         unowned Prism.Node? recv = Prism.Bridge.call_receiver(call_node);
         if (recv == null) {
           cls.instance_construct_block = lowered_blk;
         } else if (recv.type == Prism.NodeType.SELF_NODE) {
           cls.static_construct_block = lowered_blk;
         } else {
           cls.class_construct_block = lowered_blk;
         }
       }
       return;
     }


      if (mname == "attr_reader" || mname == "attr_writer" || mname == "attr_accessor") {
        //cls.is_gobject = true;
        unowned Prism.NodeList? args = Prism.Bridge.call_arguments(call_node);

        if (args == null)
          return;

        for (size_t i = 0; i < args.size; i++) {
          var sym_text = Prism.Bridge.slice(args.get(i).location);
          var prop_name = sym_text.has_prefix(":") ? sym_text.substring(1) : sym_text;

          var prop = new Ir.PropertyDecl();
          prop.name = prop_name;
          prop.rb_type = meta.var_type ?? RbType.unknown();
          prop.has_getter = (mname == "attr_reader" || mname == "attr_accessor");
          prop.has_setter = (mname == "attr_writer" || mname == "attr_accessor");
          cls.properties.add(prop);
        }
      }
    }

    private string to_pascal_case (string snake) {
      var sb = new StringBuilder();

      foreach (var part in snake.split("_")) {
        if (part.length == 0) continue;
        sb.append(part.substring(0, 1).up());

        if (part.length > 1) sb.append(part.substring(1));
      }
      return sb.str;
    }

    private Ir.MethodDecl lower_method(Prism.Node node, YardMeta meta) {
      var m = new Ir.MethodDecl();
      m.name = Sema.sanitize_rb_ident(Prism.Bridge.def_name(parser, node));
      m.line = node_line(node);
      m.source_file = this.current_file_path;

      m.is_static = (Prism.Bridge.def_receiver(node) != null);
      m.is_constructor = (m.name == "initialize");

      m.is_signal = meta.is_signal;
      m.is_delegate = meta.is_delegate;
      m.is_override = meta.is_override;
      m.is_async = meta.is_async;
      m.is_external = meta.is_extern || (meta.method_decl_name != null);



      m.generic_params.add_all(meta.generic_params);

      if (meta.throws_types.size > 0) {
        m.can_throw = true;
        foreach (var tt in meta.throws_types) {
          if (!m.throws_types.contains(tt)) m.throws_types.add(tt);
        }
      }

      if (meta.return_type != null) {
        m.return_type = meta.return_type;
        m.return_explicit = true;
      }
      else {
        m.return_type = RbType.unknown();
      }

      if (m.is_signal || m.is_delegate) {
        if (meta.return_type == null) {
          m.return_type = new RbType(TypeKind.VOID);
          m.return_explicit = false;
        }
      }
      
      if (meta.is_property || meta.is_get || meta.is_set) {
        m.is_property_accessor = true;
        m.is_setter = meta.is_set || (!meta.is_get && m.name.has_suffix("="));
      }


      if (m.is_delegate) {
        m.delegate_type_name = meta.delegate_name ?? to_pascal_case(m.name);
      }

      unowned Prism.Node? params_node = Prism.Bridge.def_params(node);

      if (params_node != null) {
        unowned Prism.NodeList reqs = Prism.Bridge.params_requireds(params_node);

        for (size_t i = 0; i < reqs.size; i++) {
          var p = new Ir.ParamDecl();


          p.name = Prism.Bridge.required_param_name(parser, reqs.get(i));

          if (meta.params.has_key(p.name)) {
            p.rb_type = meta.params[p.name];
            p.is_explicit = true;
            p.direction = meta.param_dirs[p.name];
          }
          else {
            p.rb_type = RbType.unknown();
            p.is_explicit = false;
          }

          m.params.add(p);
        }

        unowned Prism.NodeList opts = Prism.Bridge.params_optionals(params_node);

        for (size_t i = 0; i < opts.size; i++) {
          unowned Prism.Node opt = opts.get(i);
          var p = new Ir.ParamDecl();
          p.name = Prism.Bridge.opt_param_name(parser, opt);
          p.default_value = lower_expr(Prism.Bridge.opt_param_value(opt));

          if (meta.params.has_key(p.name)) {
            p.rb_type = meta.params[p.name];
            p.is_explicit = true;
          }
          else {
            p.rb_type = p.default_value.inferred_type;
          }
          m.params.add(p);
        }

      }

      unowned Prism.Node? rest_node = Prism.Bridge.params_rest(params_node);

      if (rest_node != null && rest_node.type == Prism.NodeType.REST_PARAMETER_NODE) {
        var p = new Ir.ParamDecl();
        p.name = Prism.Bridge.rest_param_name(parser, rest_node);
        p.is_rest = true;

        RbType? annotated = null;

        if (meta.params.has_key(p.name)) {
          annotated = meta.params[p.name];
        }
        else if (meta.params.has_key(@"*$(p.name)")) {
          annotated = meta.params[@"*$(p.name)"];
        }

        if (annotated != null) {
          p.rb_type = (annotated.kind == TypeKind.ARRAY)
                      ? annotated
                      : RbType.array_of(annotated);
          p.is_explicit = true;
        }
        else {
          p.rb_type = RbType.array_of(RbType.dyn());
          p.is_explicit = false;
        }
        m.params.add(p);
      }

      unowned Prism.NodeList? kw_list = Prism.Bridge.params_keywords(params_node);

      if (kw_list != null) {
        for (size_t i = 0; i < kw_list.size; i++) {
          unowned Prism.Node kw_node = kw_list.get(i);
          var p = new Ir.ParamDecl();
          p.name = Prism.Bridge.keyword_param_name(parser, kw_node);
          p.is_keyword = true;

          unowned Prism.Node? def_val = Prism.Bridge.keyword_param_value(kw_node);

          if (def_val != null) {
            p.default_value = lower_expr(def_val);
          }

          if (meta.params.has_key(p.name)) {
            p.rb_type = meta.params[p.name];
            p.is_explicit = true;
          }
          else if (meta.params.has_key(@"$(p.name):")) {
            p.rb_type = meta.params[@"$(p.name):"];
            p.is_explicit = true;
          }
          else {
            p.rb_type = RbType.unknown();
            p.is_explicit = false;
          }
          m.params.add(p);
        }
      }

      unowned Prism.Node? kw_rest = Prism.Bridge.params_keyword_rest(params_node);

      if (kw_rest != null && kw_rest.type == Prism.NodeType.KEYWORD_REST_PARAMETER_NODE) {
        var p = new Ir.ParamDecl();
        p.name = Prism.Bridge.keyword_rest_param_name(parser, kw_rest);
        p.is_keyword_rest = true;

        if (meta.params.has_key(p.name)) {
          p.rb_type = meta.params[p.name];
          p.is_explicit = true;
        }
        else if (meta.params.has_key(@"**$(p.name)")) {
          p.rb_type = meta.params[@"**$(p.name)"];
          p.is_explicit = true;
        }
        else {
          p.rb_type = RbType.hash_of(RbType.string(), RbType.dyn());
          p.is_explicit = false;
        }
        m.params.add(p);
      }


      var blk_param = Prism.Bridge.params_block_name(parser, params_node);
      m.yield_params.add_all(meta.yield_params);
      m.yield_return_type = meta.yield_return_type;

      if (blk_param != null) {
        m.block_param_name = blk_param;
        var bp = new Ir.ParamDecl();
        bp.name = blk_param;

        if (meta.params.has_key(blk_param)) {
          bp.rb_type = meta.params[blk_param];
          bp.is_explicit = true;

          if (bp.rb_type.is_nullable) {
            bp.default_value = new Ir.LiteralExpr(new RbType(TypeKind.NIL), "null");
          }
        }
        else if (meta.params.has_key(@"&$blk_param")) {
          bp.rb_type = meta.params[@"&$blk_param"];
          bp.is_explicit = true;

          if (bp.rb_type.is_nullable) {
            bp.default_value = new Ir.LiteralExpr(new RbType(TypeKind.NIL), "null");
          }
        }
        else {
          bp.rb_type = RbType.dyn();
        }
        m.params.add(bp);
      }
      
      if (Prism.Bridge.def_body(node) != null) {
        if (Prism.Bridge.def_body(node).type == Prism.NodeType.BEGIN_NODE) {
          m.body = new Ir.Block();
          m.body.statements.add(lower_stmt(Prism.Bridge.def_body(node), meta));
        }
        else {
          m.body = lower_block(Prism.Bridge.def_body(node));
        }
      }

      if (m.block_param_name == null && m.body != null && block_uses_yield_or_block_given(m.body)) {
        m.block_param_name = "_block";
        var bp = new Ir.ParamDecl();
        bp.name = "_block";
        bp.rb_type = RbType.dyn();
        m.params.add(bp);
      }
    

    if ( m.body != null) {
      if (!m.is_async && block_uses_defer(m.body)) {
          m.is_async = true;
      }
    }


    return m;
    }

    private bool block_uses_defer (Ir.Block? b) {
      if (b == null) return false;
      foreach (var s in b.statements) {
        if (stmt_uses_defer(s)) return true;
      }
      return false;
    }

    private bool stmt_uses_defer (Ir.Stmt? s) {
      if (s == null) return false;
      if (s is Ir.ExprStmt) return expr_uses_defer(((Ir.ExprStmt) s).expr);
      if (s is Ir.ReturnStmt) return expr_uses_defer(((Ir.ReturnStmt) s).value);
      if (s is Ir.AssignStmt) return expr_uses_defer(((Ir.AssignStmt) s).value);
      if (s is Ir.IfStmt) {
        var ifs = (Ir.IfStmt) s;
        return expr_uses_defer(ifs.condition) || block_uses_defer(ifs.then_block) || block_uses_defer(ifs.else_block);
      }
      if (s is Ir.WhileStmt) {
        var ws = (Ir.WhileStmt) s;
        return expr_uses_defer(ws.condition) || block_uses_defer(ws.body);
      }
      if (s is Ir.CaseStmt) {
        var cs = (Ir.CaseStmt) s;
        if (expr_uses_defer(cs.subject)) return true;
        foreach (var br in cs.branches) {
          if (block_uses_defer(br.body)) return true;
        }
        return block_uses_defer(cs.else_block);
      }
      if (s is Ir.ForStmt) {
        var fs = (Ir.ForStmt) s;
        return expr_uses_defer(fs.collection) || block_uses_defer(fs.body);
      }
      if (s is Ir.BeginRescueStmt) {
        var br = (Ir.BeginRescueStmt) s;
        if (block_uses_defer(br.try_block)) return true;
        foreach (var rc in br.rescues) {
          if (block_uses_defer(rc.body)) return true;
        }
        return block_uses_defer(br.ensure_block);
      }
      return false;
    }

    private bool expr_uses_defer (Ir.Expr? e) {
      if (e == null) return false;
      if (e is Ir.DeferExpr) return true;
      if (e is Ir.CallExpr) {
        var c = (Ir.CallExpr) e;
        if (expr_uses_defer(c.receiver)) return true;
        foreach (var arg in c.args) {
          if (expr_uses_defer(arg)) return true;
        }
        return false;
      }
      if (e is Ir.BinaryExpr) {
        var b = (Ir.BinaryExpr) e;
        return expr_uses_defer(b.left) || expr_uses_defer(b.right);
      }
      if (e is Ir.NotExpr) return expr_uses_defer(((Ir.NotExpr) e).inner);
      if (e is Ir.TernaryExpr) {
        var t = (Ir.TernaryExpr) e;
        return expr_uses_defer(t.cond) || expr_uses_defer(t.true_expr) || expr_uses_defer(t.false_expr);
      }
      return false;
    }


    private bool block_uses_yield_or_block_given (Ir.Block? blk) {
      if (blk == null) return false;
      foreach (var s in blk.statements) {
        if (stmt_uses_yield_or_block_given(s)) return true;
      }
      return false;
    }

    private bool stmt_uses_yield_or_block_given (Ir.Stmt? s) {
      if (s == null) return false;
      if (s is Ir.ExprStmt) return expr_uses_yield_or_block_given(((Ir.ExprStmt) s).expr);
      if (s is Ir.AssignStmt) return expr_uses_yield_or_block_given(((Ir.AssignStmt) s).value);
      if (s is Ir.ReturnStmt) return expr_uses_yield_or_block_given(((Ir.ReturnStmt) s).value);
      if (s is Ir.IfStmt) {
        var ifs = (Ir.IfStmt) s;
        return expr_uses_yield_or_block_given(ifs.condition) ||
               block_uses_yield_or_block_given(ifs.then_block) ||
               block_uses_yield_or_block_given(ifs.else_block);
      }
      if (s is Ir.WhileStmt) {
        var ws = (Ir.WhileStmt) s;
        return expr_uses_yield_or_block_given(ws.condition) || block_uses_yield_or_block_given(ws.body);
      }
      if (s is Ir.ForStmt) {
        var fs = (Ir.ForStmt) s;
        return expr_uses_yield_or_block_given(fs.collection) || block_uses_yield_or_block_given(fs.body);
      }
      if (s is Ir.BeginRescueStmt) {
        var br = (Ir.BeginRescueStmt) s;
        if (block_uses_yield_or_block_given(br.try_block)) return true;
        foreach (var rc in br.rescues) {
          if (block_uses_yield_or_block_given(rc.body)) return true;
        }
        return block_uses_yield_or_block_given(br.ensure_block);
      }
      return false;
    }

    private bool expr_uses_yield_or_block_given (Ir.Expr? e) {
      if (e == null) return false;
      if (e is Ir.YieldExpr) return true;
      if (e is Ir.CallExpr) {
        var c = (Ir.CallExpr) e;
        if (c.receiver == null && c.method_name == "block_given?" && c.args.size == 0) return true;
        if (expr_uses_yield_or_block_given(c.receiver)) return true;
        foreach (var arg in c.args) {
          if (expr_uses_yield_or_block_given(arg)) return true;
        }
        return false;
      }
      if (e is Ir.BinaryExpr) {
        var b = (Ir.BinaryExpr) e;
        return expr_uses_yield_or_block_given(b.left) || expr_uses_yield_or_block_given(b.right);
      }
      if (e is Ir.NotExpr) return expr_uses_yield_or_block_given(((Ir.NotExpr) e).inner);
      if (e is Ir.TernaryExpr) {
        var t = (Ir.TernaryExpr) e;
        return expr_uses_yield_or_block_given(t.cond) ||
               expr_uses_yield_or_block_given(t.true_expr) ||
               expr_uses_yield_or_block_given(t.false_expr);
      }

      return false;
    }


    internal Ir.Block lower_block(Prism.Node? body_node) {
      var block = new Ir.Block();
      block.evaluated_type = RbType.unknown();

      if (body_node == null)
        return block;

      if (body_node.type == Prism.NodeType.STATEMENTS_NODE) {
        unowned Prism.NodeList stmts = Prism.Bridge.statements_body(body_node);

        for (size_t i = 0; i < stmts.size; i++) {
          unowned Prism.Node child = stmts.get(i);
          var meta = consume_leading_yard(child);
          var ir_stmt = lower_stmt(child, meta);

          if (ir_stmt != null)
            block.statements.add(ir_stmt);
        }
      }
      return block;
    }

    private Ir.IfStmt lower_unless (Prism.Node node) {
      var ifs = new Ir.IfStmt();
      var not_expr = new Ir.NotExpr();
      not_expr.inner = lower_expr(Prism.Bridge.unless_predicate(node));
      not_expr.inferred_type = RbType.bool();
      ifs.condition = not_expr;

      ifs.then_block = lower_block(Prism.Bridge.unless_statements(node));
      unowned Prism.Node? el = Prism.Bridge.unless_else(node);

      if (el != null && el.type == Prism.NodeType.ELSE_NODE) {
        ifs.else_block = lower_block(Prism.Bridge.else_statements(el));
      }
      return ifs;
    }

    private Ir.WhileStmt lower_while (Prism.Node node) {
      var ws = new Ir.WhileStmt();
      var raw_cond = lower_expr(Prism.Bridge.while_predicate(node));

      if (node.type == Prism.NodeType.UNTIL_NODE) {
        var ne = new Ir.NotExpr();
        ne.inner = raw_cond;
        ne.inferred_type = RbType.bool();
        ws.condition = ne;
      }
      else {
        ws.condition = raw_cond;
      }
      ws.body = lower_block(Prism.Bridge.while_statements(node));
      return ws;
    }

    private Ir.CaseStmt lower_case (Prism.Node node) {
      var cs = new Ir.CaseStmt();
      unowned Prism.Node? pred = Prism.Bridge.case_predicate(node);

      if (pred != null) cs.subject = lower_expr(pred);

      unowned Prism.NodeList conds = Prism.Bridge.case_conditions(node);

      for (size_t i = 0; i < conds.size; i++) {
        unowned Prism.Node wn = conds.get(i);
        var br = new Ir.CaseBranch();
        unowned Prism.NodeList wconds = Prism.Bridge.when_conditions(wn);

        for (size_t j = 0; j < wconds.size; j++) {
          br.matches.add(lower_expr(wconds.get(j)));
        }
        br.body = lower_block(Prism.Bridge.when_statements(wn));
        cs.branches.add(br);
      }

      unowned Prism.Node? el = Prism.Bridge.case_else(node);

      if (el != null && el.type == Prism.NodeType.ELSE_NODE) {
        cs.else_block = lower_block(Prism.Bridge.else_statements(el));
      }
      return cs;
    }

    private Ir.Stmt? lower_stmt(Prism.Node node, YardMeta meta) {
      var stmt = lower_stmt_inner(node, meta);
      if (stmt != null && stmt.line == 0) {
        stmt.line = node_line(node);
      }
      if (stmt.source_file == null) {
        stmt.source_file = this.current_file_path;
      }

      return stmt;
    }

    private Ir.Stmt? lower_stmt_inner(Prism.Node node, YardMeta meta) {
      var ctx = NodeLowerContext() {
        parser = parser, node = node, loader = this
      };

      foreach (var nl in NodeLowerer.lowerers) {
        nl.lower_stmt_node(ref ctx);

        if (ctx.is_stopped && ctx.lowered_stmt != null) return ctx.lowered_stmt;
      }

      switch (node.type) {
      case Prism.NodeType.LOCAL_VARIABLE_WRITE_NODE : {
          var assign = new Ir.AssignStmt();
          assign.target_kind = Ir.AssignTargetKind.LOCAL;
          assign.target_name = Prism.Bridge.local_write_name(parser, node);
          assign.explicit_type = meta.var_type;
          assign.value = lower_expr(Prism.Bridge.local_write_value(node));
          return assign;
      }

      case Prism.NodeType.UNLESS_NODE : {
          return lower_unless(node);

      }

      case Prism.NodeType.STRING_NODE : {
          if (Prism.Bridge.string_is_heredoc(node)) {
            return new Ir.InlineValaStmt(Prism.Bridge.string_unescaped(node));
          }
          var expr_stmt = new Ir.ExprStmt();
          expr_stmt.expr = lower_expr(node);
          return expr_stmt;
      }

      case Prism.NodeType.INTERPOLATED_STRING_NODE : {
          if (Prism.Bridge.string_is_heredoc(node)) {
            return new Ir.InlineValaStmt(Prism.Bridge.string_unescaped(node));
          }
          var expr_stmt = new Ir.ExprStmt();
          expr_stmt.expr = lower_expr(node);
          return expr_stmt;
      }




      case Prism.NodeType.WHILE_NODE
        : case Prism.NodeType.UNTIL_NODE
        : return lower_while(node);

      case Prism.NodeType.CASE_NODE
        : return lower_case(node);

      case Prism.NodeType.INSTANCE_VARIABLE_WRITE_NODE: {
          var assign = new Ir.AssignStmt ();

if (meta.var_type != null) {
    assign.explicit_type = meta.var_type;
}

          assign.target_kind = Ir.AssignTargetKind.IVAR;
          assign.target_name = Prism.Bridge.ivar_write_name(parser, node);
          assign.explicit_type = meta.var_type;
          assign.value = lower_expr(Prism.Bridge.ivar_write_value(node));
          return assign;
      }


      case Prism.NodeType.CLASS_VARIABLE_WRITE_NODE : {
          var assign = new Ir.AssignStmt();
          assign.target_kind = Ir.AssignTargetKind.CVAR;
          assign.target_name = Prism.Bridge.cvar_write_name(parser, node);
          assign.explicit_type = meta.var_type;
          assign.value = lower_expr(Prism.Bridge.cvar_write_value(node));
          return assign;
      }

      case Prism.NodeType.RETURN_NODE : {
          var ret = new Ir.ReturnStmt();
          unowned Prism.NodeList? args = Prism.Bridge.return_arguments(node);

          if (args != null && args.size > 0) {
            ret.value = lower_expr(args.get(0));
          }
          return ret;
      }

      case Prism.NodeType.NEXT_NODE : {
          var nxt = new Ir.NextStmt();
          unowned Prism.NodeList? args = Prism.Bridge.next_arguments(node);

          if (args != null && args.size > 0) {
            nxt.value = lower_expr(args.get(0));
          }
          return nxt;
      }

      case Prism.NodeType.BREAK_NODE : {
          var brk = new Ir.BreakStmt();
          unowned Prism.NodeList? args = Prism.Bridge.break_arguments(node);

          if (args != null && args.size > 0) {
            brk.value = lower_expr(args.get(0));
          }
          return brk;
      }

      // Inside lower_stmt:
      case Prism.NodeType.FOR_NODE : {
          var f = new Ir.ForStmt();
          f.var_name = Prism.Bridge.for_var_name(parser, node);
          f.collection = lower_expr(Prism.Bridge.for_collection(node));
          f.body = lower_block(Prism.Bridge.for_statements(node));
          f.elem_type = RbType.unknown();
          return f;
      }

      case Prism.NodeType.IF_NODE
        : return lower_if(node);

        default : {
          var expr_stmt = new Ir.ExprStmt();
          expr_stmt.line = node_line(node);
          expr_stmt.expr = lower_expr(node);
          return expr_stmt;
        }

      }
    }

    private Ir.IfStmt lower_if(Prism.Node node) {
      var ifs = new Ir.IfStmt();
      ifs.condition = lower_expr(Prism.Bridge.if_predicate(node));
      ifs.then_block = lower_block(Prism.Bridge.if_statements(node));

      unowned Prism.Node? sub = Prism.Bridge.if_subsequent(node);

      if (sub != null) {
        if (sub.type == Prism.NodeType.ELSE_NODE) {
          ifs.else_block = lower_block(Prism.Bridge.else_statements(sub));
        }
        else if (sub.type == Prism.NodeType.IF_NODE) {
          // Handles elsif by nesting an IfStmt inside else_block
          var nested_block = new Ir.Block();
          nested_block.evaluated_type = RbType.unknown();
          nested_block.statements.add(lower_if(sub));
          ifs.else_block = nested_block;
        }
      }
      return ifs;
    }

    private void extract_keyword_pairs (Prism.Node kw_hash_node, Gee.HashMap<string, Ir.Expr> target) {
      unowned Prism.NodeList? elems = Prism.Bridge.hash_elements(kw_hash_node);

      if (elems == null) return;

      for (size_t i = 0; i < elems.size; i++) {
        unowned Prism.Node assoc = elems.get(i);

        if (assoc.type != Prism.NodeType.ASSOC_NODE) continue;

        unowned Prism.Node key_node = Prism.Bridge.assoc_key(assoc);
        unowned Prism.Node val_node = Prism.Bridge.assoc_value(assoc);

        string key_name;

        if (key_node.type == Prism.NodeType.SYMBOL_NODE) {
          key_name = Prism.Bridge.symbol_name(parser, key_node);
        }
        else {
          key_name = Prism.Bridge.slice(key_node.location).replace(":", "").replace("\"", "");
        }

        target[key_name] = lower_expr(val_node);
      }
    }

    internal Ir.Expr lower_expr(Prism.Node node) {
      var expr = lower_expr_inner(node);
      if (expr.line == 0) {
        expr.line = node_line(node);
      }
      return expr;
    }

    private Ir.Expr lower_expr_inner(Prism.Node node) {
      var ctx = NodeLowerContext() {
        parser = parser, node = node, loader = this
      };

      foreach (var nl in NodeLowerer.lowerers) {
        nl.lower_expr_node(ref ctx);

        if (ctx.is_stopped && ctx.lowered_expr != null) return ctx.lowered_expr;
      }

      switch (node.type) {
      case Prism.NodeType.SPLAT_NODE : {
          unowned Prism.Node? inner = Prism.Bridge.splat_expression(node);
          var sp = new Ir.SplatExpr();

          if (inner != null) {
            sp.expr = lower_expr(inner);
          }
          return sp;
      }

      case Prism.NodeType.IF_NODE : {
          var tern = new Ir.TernaryExpr();
          tern.cond = lower_expr(Prism.Bridge.if_predicate(node));

          var then_blk = lower_block(Prism.Bridge.if_statements(node));
          tern.true_expr = (then_blk.statements.size > 0 && then_blk.statements.get(then_blk.statements.size - 1) is Ir.ExprStmt)
                           ? ((Ir.ExprStmt) then_blk.statements.get(then_blk.statements.size - 1)).expr
                           : new Ir.LiteralExpr(new RbType(TypeKind.NIL), "null");

          unowned Prism.Node? sub = Prism.Bridge.if_subsequent(node);

          if (sub != null && sub.type == Prism.NodeType.ELSE_NODE) {
            var else_blk = lower_block(Prism.Bridge.else_statements(sub));
            tern.false_expr = (else_blk.statements.size > 0 && else_blk.statements.get(else_blk.statements.size - 1) is Ir.ExprStmt)
                              ? ((Ir.ExprStmt) else_blk.statements.get(else_blk.statements.size - 1)).expr
                              : new Ir.LiteralExpr(new RbType(TypeKind.NIL), "null");
          }
          else if (sub != null && sub.type == Prism.NodeType.IF_NODE) {
            tern.false_expr = lower_expr(sub);
          }
          else {
            tern.false_expr = new Ir.LiteralExpr(new RbType(TypeKind.NIL), "null");
          }

          tern.inferred_type = RbType.unknown();
          return tern;
      }

      case Prism.NodeType.INTEGER_NODE
        : return new Ir.LiteralExpr(RbType.int64(), Prism.Bridge.slice(node.location));

      case Prism.NodeType.FLOAT_NODE
        : return new Ir.LiteralExpr(new RbType(TypeKind.FLOAT),
                                    Prism.Bridge.slice(node.location));

      case Prism.NodeType.STRING_NODE : {
          if (Prism.Bridge.string_is_heredoc(node)) {
            return new Ir.InlineValaExpr(Prism.Bridge.string_unescaped(node).strip());
          }
          var raw = Prism.Bridge.slice(node.location);

          if (raw.has_prefix("'") && raw.has_suffix("'") && raw.length >= 2) {
            raw = "\"" + raw.substring(1, raw.length - 2).replace("\"", "\\\"") + "\"";
          }

          return new Ir.LiteralExpr(RbType.string(), raw);
      }







      // Inside lower_expr:
      case Prism.NodeType.RANGE_NODE : {
          var r = new Ir.RangeExpr();
          unowned Prism.Node? l = Prism.Bridge.range_left(node);
          unowned Prism.Node? rt = Prism.Bridge.range_right(node);
          r.start_expr = l != null ? lower_expr (l) : new Ir.LiteralExpr(RbType.int64(), "0");

          r.end_expr = rt != null ? lower_expr (rt) : new Ir.LiteralExpr(RbType.int64(), "0");

          r.is_exclusive = Prism.Bridge.range_exclude_end(node);
          r.inferred_type = new RbType(TypeKind.RANGE);
          return r;
      }

      case Prism.NodeType.SYMBOL_NODE : {
          var clean = Prism.Bridge.slice(node.location).strip();

          if (clean.has_prefix(":"))  clean = clean.substring(1);

          if (clean.has_suffix(":"))  clean = clean.substring(0, clean.length - 1);
          var lit = new Ir.LiteralExpr(RbType.string(), @"\"$clean\"");
          lit.is_symbol = true;
          return lit;
      }


      case Prism.NodeType.INTERPOLATED_STRING_NODE
        : return lower_interp_parts(Prism.Bridge.interpolated_string_parts(node));


      case Prism.NodeType.CONSTANT_PATH_NODE : {
          var v = new Ir.VarRefExpr();
          v.kind = Ir.AssignTargetKind.LOCAL;
          v.name = flatten_constant_path(node);
          v.inferred_type = RbType.unknown();
          return v;
      }

      case Prism.NodeType.LAMBDA_NODE : {
          var lam = new Ir.LambdaExpr();
          unowned Prism.NodeList? lparams = Prism.Bridge.lambda_params(node);

          if (lparams != null) {
            for (size_t i = 0; i < lparams.size; i++) {
              var p = new Ir.ParamDecl();
              p.name = Prism.Bridge.required_param_name(parser, lparams.get(i));
              p.rb_type = RbType.unknown();
              lam.params.add(p);
            }
          }
          lam.body = lower_block(Prism.Bridge.lambda_body(node));
          lam.inferred_type = RbType.unknown();
          return lam;
      }

      case Prism.NodeType.YIELD_NODE : {
          var y = new Ir.YieldExpr();
          unowned Prism.NodeList? yargs = Prism.Bridge.yield_arguments(node);

          if (yargs != null) {
            for (size_t i = 0; i < yargs.size; i++) {
              y.args.add(lower_expr(yargs.get(i)));
            }
          }
          y.inferred_type = RbType.unknown();
          return y;
      }


      case Prism.NodeType.TRUE_NODE
        : return new Ir.LiteralExpr(RbType.bool(), "true");

      case Prism.NodeType.FALSE_NODE
        : return new Ir.LiteralExpr(RbType.bool(), "false");

      case Prism.NodeType.NIL_NODE
        : return new Ir.LiteralExpr(new RbType(TypeKind.NIL), "null");

      case Prism.NodeType.SELF_NODE: {
        var v = new Ir.VarRefExpr();
        v.kind = Ir.AssignTargetKind.LOCAL;
        v.name = "self";
        v.inferred_type = RbType.unknown();
        return v;
      }

      case Prism.NodeType.GLOBAL_VARIABLE_READ_NODE: {
        //stdout.printf(@"GLOBAL_0: $(Prism.Bridge.var_read_name(parser, node))\n");
        var name = Prism.Bridge.var_read_name(parser, node);
        //stderr.printf("GVAR: %s\n",name);
        var v = new Ir.VarRefExpr();
        v.kind = Ir.AssignTargetKind.LOCAL;

        if (name == "$0") {
          v.name = "_rb_progname";
          v.inferred_type = RbType.string();
        }
        else if (name == "$?" || Prism.Bridge.slice(node.location).strip() == "$?") {
          v.name = "$?";
          v.inferred_type = RbType.int64();
        }

        else {
          v.name = name;
          v.inferred_type = RbType.unknown();
        }



        return v;
      }

      case Prism.NodeType.LOCAL_VARIABLE_READ_NODE:
      case Prism.NodeType.CONSTANT_READ_NODE: {
        var v = new Ir.VarRefExpr();
        v.kind = Ir.AssignTargetKind.LOCAL;
        v.name = Prism.Bridge.var_read_name(parser, node);
        v.inferred_type = RbType.unknown();
        return v;
      }

      case Prism.NodeType.INSTANCE_VARIABLE_READ_NODE: {
        var v = new Ir.VarRefExpr();
        v.kind = Ir.AssignTargetKind.IVAR;
        v.name = Prism.Bridge.var_read_name(parser, node);
        v.inferred_type = RbType.unknown();
        return v;
      }

      case Prism.NodeType.CLASS_VARIABLE_READ_NODE: {
        var v = new Ir.VarRefExpr();
        v.kind = Ir.AssignTargetKind.CVAR;
        v.name = Prism.Bridge.var_read_name(parser, node);
        v.inferred_type = RbType.unknown();
        return v;
      }

      case Prism.NodeType.CALL_NODE:
        return lower_call(node);

      case Prism.NodeType.ARRAY_NODE: {
        var arr = new Ir.ArrayExpr();
        arr.inferred_type = RbType.unknown();
        unowned Prism.NodeList elems = Prism.Bridge.array_elements(node);

        for (size_t i = 0; i < elems.size; i++) {
          arr.elements.add(lower_expr(elems.get(i)));
        }
        return arr;
      }

      case Prism.NodeType.SUPER_NODE:
      case Prism.NodeType.FORWARDING_SUPER_NODE: {
        var sup = new Ir.SuperExpr();
        sup.inferred_type = RbType.unknown();

        if (node.type == Prism.NodeType.SUPER_NODE) {
          unowned Prism.NodeList? sargs = Prism.Bridge.super_arguments(node);

          if (sargs != null) {
            for (size_t i = 0; i < sargs.size; i++) {
              unowned Prism.Node arg = sargs.get(i);

              if (arg.type == Prism.NodeType.KEYWORD_HASH_NODE) {
                extract_keyword_pairs(arg, sup.named_args);
              }
              else {
                sup.args.add(lower_expr(arg));
              }
            }
          }
        }
        return sup;
      }

      case Prism.NodeType.KEYWORD_HASH_NODE: {
        var h = new Ir.HashExpr();
        unowned Prism.NodeList? kw_elems = Prism.Bridge.keyword_hash_elements(node);
        if (kw_elems != null) {
          for (size_t j = 0; j < kw_elems.size; j++) {
            unowned Prism.Node el = kw_elems.get(j);
            if (el.type == Prism.NodeType.ASSOC_NODE) {
              unowned Prism.Node? k_node = Prism.Bridge.assoc_key(el);
              unowned Prism.Node? v_node = Prism.Bridge.assoc_value(el);
              if (k_node != null && v_node != null) {
                var kexpr = lower_expr(k_node);
                var vexpr = lower_expr(v_node);
                h.entries.add(new Ir.HashEntry() { key = kexpr, value = vexpr });
              }
            }
          }
        }
        return h;
      }



      case Prism.NodeType.HASH_NODE : {
          var h = new Ir.HashExpr();
          h.inferred_type = RbType.unknown();
          unowned Prism.NodeList elems = Prism.Bridge.hash_elements(node);

          for (size_t i = 0; i < elems.size; i++) {
            unowned Prism.Node assoc = elems.get(i);
            unowned var k = Prism.Bridge.assoc_key(assoc);
            unowned var v = Prism.Bridge.assoc_value(assoc);

            if (k != null && v != null) {
              var entry = new Ir.HashEntry();
              entry.key = lower_expr(k);
              entry.value = lower_expr(v);
              h.entries.add(entry);
            }
          }
          return h;
      }

      case Prism.NodeType.LOCAL_VARIABLE_OPERATOR_WRITE_NODE:
      case Prism.NodeType.INSTANCE_VARIABLE_OPERATOR_WRITE_NODE:
      case Prism.NodeType.CLASS_VARIABLE_OPERATOR_WRITE_NODE: {
        var ca = new Ir.CompoundAssignExpr();

        if (node.type == Prism.NodeType.LOCAL_VARIABLE_OPERATOR_WRITE_NODE) {
          ca.target_kind = Ir.AssignTargetKind.LOCAL;
        }
        else if (node.type == Prism.NodeType.INSTANCE_VARIABLE_OPERATOR_WRITE_NODE) {
          ca.target_kind = Ir.AssignTargetKind.IVAR;
        }
        else {
          ca.target_kind = Ir.AssignTargetKind.CVAR;
        }
        ca.target_name = Prism.Bridge.op_write_name(parser, node);
        ca.op = Prism.Bridge.op_write_operator(parser, node);
        ca.value = lower_expr(Prism.Bridge.op_write_value(node));
        ca.inferred_type = RbType.unknown();
        return ca;
      }

      case Prism.NodeType.LOCAL_VARIABLE_OR_WRITE_NODE:
      case Prism.NodeType.INSTANCE_VARIABLE_OR_WRITE_NODE:
      case Prism.NodeType.CLASS_VARIABLE_OR_WRITE_NODE: {
        var oa = new Ir.OrAssignExpr();

        if (node.type == Prism.NodeType.LOCAL_VARIABLE_OR_WRITE_NODE) {
          oa.target_kind = Ir.AssignTargetKind.LOCAL;
        }
        else if (node.type == Prism.NodeType.INSTANCE_VARIABLE_OR_WRITE_NODE) {
          oa.target_kind = Ir.AssignTargetKind.IVAR;
        }
        else {
          oa.target_kind = Ir.AssignTargetKind.CVAR;
        }
        oa.target_name = Prism.Bridge.or_write_name(parser, node);
        oa.value = lower_expr(Prism.Bridge.or_write_value(node));
        oa.inferred_type = RbType.unknown();
        //oa.inferred_type = RbType.unknown ();
        return oa;
      }

      case Prism.NodeType.PARENTHESES_NODE: {
        unowned Prism.Node? body = Prism.Bridge.parentheses_body(node);

        if (body != null) {
          if (body.type == Prism.NodeType.STATEMENTS_NODE) {
            unowned Prism.NodeList stmts = Prism.Bridge.statements_body(body);

            if (stmts.size > 0) {
              return lower_expr(stmts.get(stmts.size - 1));
            }
          }
          else {
            return lower_expr(body);
          }
        }
        return new Ir.LiteralExpr(new RbType(TypeKind.NIL), "null");
      }

      case Prism.NodeType.AND_NODE : {
          var bin = new Ir.BinaryExpr();
          bin.op = "&&";
          bin.left = lower_expr(Prism.Bridge.and_left(node));
          bin.right = lower_expr(Prism.Bridge.and_right(node));
          return bin;
      }

      case Prism.NodeType.OR_NODE: {
        var bin = new Ir.BinaryExpr();
        bin.op = "||";
        bin.left = lower_expr(Prism.Bridge.or_left(node));
        bin.right = lower_expr(Prism.Bridge.or_right(node));
        return bin;
      }
      
      case Prism.NodeType.LOCAL_VARIABLE_WRITE_NODE:
      case Prism.NodeType.INSTANCE_VARIABLE_WRITE_NODE:
      case Prism.NodeType.CLASS_VARIABLE_WRITE_NODE: {
        var ia = new Ir.InlineAssignExpr();
        if (node.type == Prism.NodeType.LOCAL_VARIABLE_WRITE_NODE) {
          ia.target_kind = Ir.AssignTargetKind.LOCAL;
          ia.target_name = Prism.Bridge.local_write_name(parser, node);
          ia.value = lower_expr(Prism.Bridge.local_write_value(node));
        } else if (node.type == Prism.NodeType.INSTANCE_VARIABLE_WRITE_NODE) {
          ia.target_kind = Ir.AssignTargetKind.IVAR;
          ia.target_name = Prism.Bridge.ivar_write_name(parser, node);
          ia.value = lower_expr(Prism.Bridge.ivar_write_value(node));
        } else {
          ia.target_kind = Ir.AssignTargetKind.CVAR;
          ia.target_name = Prism.Bridge.cvar_write_name(parser, node);
          ia.value = lower_expr(Prism.Bridge.cvar_write_value(node));
        }
        return ia;
      }



      default:
        return new Ir.LiteralExpr(RbType.unknown(), Prism.Bridge.slice(node.location));
      }

    }

    private string flatten_constant_path (Prism.Node node) {
      if (node.type == Prism.NodeType.CONSTANT_READ_NODE) {
        return Prism.Bridge.var_read_name(parser, node);
      }

      if (node.type == Prism.NodeType.CONSTANT_PATH_NODE) {
        var child_name = Prism.Bridge.constant_path_name(parser, node);
        unowned Prism.Node? parent = Prism.Bridge.constant_path_parent(node);

        if (parent != null) {
          var parent_str = flatten_constant_path(parent);

          if (parent_str.length > 0) return @"$parent_str.$child_name";
        }
        return child_name;
      }
      return Prism.Bridge.slice(node.location).replace("::", ".");
    }

    // Inside PrismLoader.lower_call:
    private Ir.Expr lower_call (Prism.Node node) {
      var mname = Prism.Bridge.call_name(parser, node);
      unowned Prism.Node? recv = Prism.Bridge.call_receiver(node);
      unowned Prism.NodeList? args = Prism.Bridge.call_arguments(node);

      if (recv != null && args != null && args.size == 1 && is_binary_op(mname)) {
        var bin = new Ir.BinaryExpr();
        bin.op = mname;
        bin.left = lower_expr(recv);
        bin.right = lower_expr(args.get(0));
        bin.inferred_type = RbType.unknown();
        return bin;
      }

      if (recv != null && (args == null || args.size == 0) && mname == "!") {
        var ne = new Ir.NotExpr();
        ne.inner = lower_expr(recv);
        ne.inferred_type = RbType.bool();
        return ne;
      }


      var call = new Ir.CallExpr();
      call.method_name = mname;
      call.receiver = recv != null ? lower_expr (recv) : null;

      call.inferred_type = RbType.unknown();

      if (args != null) {
        for (size_t i = 0; i < args.size; i++) {
          unowned Prism.Node arg_node = args.get(i);

          if (arg_node.type == Prism.NodeType.KEYWORD_HASH_NODE) {
            unowned Prism.NodeList? kw_elems = Prism.Bridge.keyword_hash_elements(arg_node);

            if (kw_elems != null) {
              for (size_t j = 0; j < kw_elems.size; j++) {
                unowned Prism.Node el = kw_elems.get(j);

                if (el.type == Prism.NodeType.ASSOC_NODE) {
                  unowned Prism.Node? k_node = Prism.Bridge.assoc_key(el);
                  unowned Prism.Node? v_node = Prism.Bridge.assoc_value(el);
                  string key_str = (k_node != null) ? extract_symbol_or_string_key(k_node) : "";

                  if (v_node != null) {
                    call.args.add(new Ir.KeywordArgExpr(key_str, lower_expr(v_node)));
                  }
                }
                else if (el.type == Prism.NodeType.ASSOC_SPLAT_NODE) {
                  unowned Prism.Node? v_node = Prism.Bridge.assoc_splat_value(el);
                  call.args.add(new Ir.AssocSplatExpr(v_node != null ? lower_expr(v_node) : null));
                }
              }
            }
          }
          else {
            call.args.add(lower_expr(arg_node));
          }
        }
      }


      unowned Prism.Node? blk = Prism.Bridge.call_block(node);

      if (blk != null) {
       if (blk.type == Prism.NodeType.BLOCK_NODE) {
         unowned Prism.NodeList? bparams = Prism.Bridge.block_params(blk);
         call.block_rest_param = Prism.Bridge.block_rest_param(parser, blk);
         var destruct_stmts = new Gee.ArrayList<Ir.Stmt> ();

         if (bparams != null) {
           for (size_t i = 0; i < bparams.size; i++) {
             unowned Prism.Node bp_node = bparams.get(i);
             if (bp_node.type == Prism.NodeType.MULTI_TARGET_NODE) {
               var tmp_param = @"_destruct_$(destruct_counter++)";
               call.block_params.add(tmp_param);
               var raw_slice = Prism.Bridge.slice(bp_node.location).strip();
               if (raw_slice.has_prefix("(") && raw_slice.has_suffix(")")) {
                 raw_slice = raw_slice.substring(1, raw_slice.length - 2);
               }
               var parts = raw_slice.split(",");
               for (int pi = 0; pi < parts.length; pi++) {
                 var target_name = parts[pi].strip();
                 if (target_name.length == 0 || target_name == "_") continue;
                 var recv_ref = new Ir.VarRefExpr();
                 recv_ref.kind = Ir.AssignTargetKind.LOCAL;
                 recv_ref.name = tmp_param;
                 recv_ref.inferred_type = RbType.unknown();

                 var idx_call = new Ir.CallExpr();
                 idx_call.receiver = recv_ref;
                 idx_call.method_name = "[]";
                 idx_call.args.add(new Ir.LiteralExpr(RbType.int64(), pi.to_string()));
                 idx_call.inferred_type = RbType.unknown();

                 var assign = new Ir.AssignStmt();
                 assign.target_kind = Ir.AssignTargetKind.LOCAL;
                 assign.target_name = target_name;
                 assign.value = idx_call;
                 destruct_stmts.add(assign);
               }
             } else {
               call.block_params.add(Prism.Bridge.required_param_name(parser, bp_node));
             }
           }
         }
         call.iterator_block = lower_block(Prism.Bridge.block_body(blk));
         for (int di = destruct_stmts.size - 1; di >= 0; di--) {
           call.iterator_block.statements.insert(0, destruct_stmts.get(di));
         }
       }

        else if (blk.type == Prism.NodeType.BLOCK_ARGUMENT_NODE) {
          unowned Prism.Node? expr_node = Prism.Bridge.block_arg_expression(blk);

          if (expr_node != null && expr_node.type == Prism.NodeType.SYMBOL_NODE) {
            // Synthesize `{ |_it| _it.<sym>() }` so `map(&:upcase)` and `proc(&:upcase)` both work!
            var sym_name = extract_symbol_or_string_key(expr_node);
            var it_ref = new Ir.VarRefExpr();
            it_ref.kind = Ir.AssignTargetKind.LOCAL;
            it_ref.name = "_it";
            it_ref.inferred_type = RbType.unknown();

            var inner_call = new Ir.CallExpr();
            inner_call.receiver = it_ref;
            inner_call.method_name = sym_name;
            inner_call.inferred_type = RbType.unknown();

            var estmt = new Ir.ExprStmt();
            estmt.expr = inner_call;

            var synth_block = new Ir.Block();
            synth_block.evaluated_type = RbType.unknown();
            synth_block.statements.add(estmt);

            call.block_params.add("_it");
            call.iterator_block = synth_block;
          }
          else if (expr_node != null) {
            // `&my_proc` or `&method(:on_click)` -> pass directly as final argument
            call.args.add(lower_expr(expr_node));
          }
        }
      }

       // 0. `defer` / `defer bar(...)` -> Ir.DeferExpr (`yield;` / `yield bar(...);`)
       if (call.receiver == null && call.method_name == "defer" && call.iterator_block == null) {
         var d = new Ir.DeferExpr();
         d.line = call.line;
         if (call.args.size == 1) {
           d.target = call.args.get(0);
         } else if (call.args.size > 1) {
           throw new GLib.IOError.INVALID_DATA(@"$(current_file_path):$(call.line): R2V compile-error: `defer` accepts at most 1 call expression");
         }
         d.inferred_type = RbType.unknown();
         return d;
       }
       
     // 0b. `await async_call(...)` -> Ir.AwaitExpr
     if (call.receiver == null && call.method_name == "await" && call.args.size == 1 && call.iterator_block == null) {
       var aw = new Ir.AwaitExpr();
       aw.line = call.line;
       aw.target = call.args.get(0);
       aw.inferred_type = RbType.unknown();
       return aw;
     }
         


      // 1. Method(:foo) / method(:foo) / obj.method(:foo) -> Ir.MethodRefExpr
      bool is_method_lookup = (call.method_name == "method") || (call.method_name == "Method" && call.receiver == null) ||
                              (call.method_name == "new" && call.receiver is Ir.VarRefExpr &&
                               ((Ir.VarRefExpr) call.receiver).name == "Method");

      if (is_method_lookup && call.args.size == 1 && call.args.get(0) is Ir.LiteralExpr) {
        var sym_lit = (Ir.LiteralExpr) call.args.get(0);
        // Strip quotes from lowered symbol literal ("\"on_click\"" -> "on_click")
        var target_name = sym_lit.raw_value.replace("\"", "");
        var mref = new Ir.MethodRefExpr();
        mref.receiver = (call.receiver is Ir.VarRefExpr && ((Ir.VarRefExpr) call.receiver).name == "Method")
                        ? null
                        : call.receiver;
        mref.method_name = target_name;
        mref.inferred_type = RbType.unknown();
        return mref;
      }

      // 2. proc { |x| ... } / lambda { |x| ... } / Proc.new { |x| ... } -> Ir.LambdaExpr
      bool is_proc_ctor = call.iterator_block != null && (
        (call.receiver == null && (call.method_name == "proc" || call.method_name == "lambda")) ||
        (call.method_name == "new" && call.receiver is Ir.VarRefExpr &&
         ((Ir.VarRefExpr) call.receiver).name == "Proc")
        );

      if (is_proc_ctor) {
        var lam = new Ir.LambdaExpr();

        foreach (var bp in call.block_params) {
          var p = new Ir.ParamDecl();
          p.name = bp;
          p.rb_type = RbType.unknown();
          lam.params.add(p);
        }
        lam.body = call.iterator_block;
        lam.inferred_type = RbType.unknown();
        return lam;
      }

      return call;
    }

private int destruct_counter = 0;

    private string extract_symbol_or_string_key (Prism.Node k_node) {
      if (k_node.type == Prism.NodeType.SYMBOL_NODE) {
        return Prism.Bridge.symbol_value(parser, k_node);
      }

      if (k_node.type == Prism.NodeType.STRING_NODE) {
        return Prism.Bridge.string_value(parser, k_node);
      }
      var raw = Prism.Bridge.node_source(parser, k_node);

      if (raw.has_prefix(":"))  return raw.substring(1);

      if (raw.has_suffix(":"))  return raw.substring(0, raw.length - 1);
      return raw;
    }

    private bool is_binary_op(string op) {
      return op == "+" || op == "-" || op == "*" || op == "/" || op == "%" ||
             op == "==" || op == "!=" || op == "<" || op == ">" || op == "<=" || op == ">=" ||
             op == "=~" || op == "!~" || op == "|" || op == "&" || op == "^";
    }



    private Ir.MethodDecl build_extern_method (YardMeta meta) {
      var m = new Ir.MethodDecl();
      m.name = meta.method_decl_name;
      m.is_external = true;
      m.return_explicit = true;
      m.return_type = meta.return_type ?? new RbType(TypeKind.VOID);

      foreach (var entry in meta.params.entries) {
        var p = new Ir.ParamDecl();
        p.name = entry.key;
        p.rb_type = entry.value;
        p.is_explicit = true;
        m.params.add(p);
        p.direction = meta.param_dirs[p.name];
      }
      return m;
    }

  }
}
