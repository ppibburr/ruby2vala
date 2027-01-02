namespace Ruby2Vala.Sema {



  public class TypeAnalyzer : Object {
    internal int rescue_depth = 0;
    internal SymbolTable symtab {get; set;}
    internal ClassSymbol? current_class = null;
    private RbType? collected_return_type = null;
    private Gee.ArrayList<Ir.ArrayExpr> pending_empty_arrays = new Gee.ArrayList<Ir.ArrayExpr> ();
    internal RbType? current_loop_break_type = null;
    internal RbType? current_block_yield_type = null;
    internal Ir.Program? current_program { get; set; }
    private Gee.HashSet<Ir.ParamDecl> seen_rest_params = new Gee.HashSet<Ir.ParamDecl> ();
    public TypeAnalyzer(SymbolTable st = new SymbolTable()) {
      Object(symtab : st);
    }

    private Gee.ArrayList<ClassSymbol> get_sorted_classes () {
      var sorted = new Gee.ArrayList<ClassSymbol> ();
      var visited = new Gee.HashSet<string> ();

      foreach (var csym in symtab.classes.values) {
        visit_class_topo(csym, sorted, visited);
      }
      return sorted;
    }

    private bool vapi_pass_started = false;

    public void ensure_package(string pkg) {
      if (current_program == null) return;

      foreach (var existing in current_program.packages) {
        if (existing == pkg) return;
      }
      current_program.packages.add(pkg);
      if (vapi_pass_started) {
        var single = new Gee.ArrayList<string> ();
        single.add(pkg);
        VapiLoader.load_packages_into(single, symtab);
      }
    }


    private void visit_class_topo (ClassSymbol csym, Gee.ArrayList<ClassSymbol> sorted, Gee.HashSet<string> visited) {
      if (visited.contains(csym.decl.name))  return;
      visited.add(csym.decl.name);

      if (csym.decl.super_class != null && symtab.classes.has_key(csym.decl.super_class)) {
        visit_class_topo(symtab.classes[csym.decl.super_class], sorted, visited);
      }

      foreach (var iface in csym.decl.interfaces) {
        if (symtab.classes.has_key(iface)) {
          visit_class_topo(symtab.classes[iface], sorted, visited);
        }
      }
      sorted.add(csym);
    }

    private Ir.MethodDecl? find_in_hierarchy(ClassSymbol ? start, string name, bool search_signals = false, Gee.HashSet<string>? visited = null) {
      if (start == null) return null;
      var seen = visited ?? new Gee.HashSet<string> ();

      if (seen.contains(start.decl.name))  return null;
      seen.add(start.decl.name);

      // Search included interfaces first (Ruby MRO order: last included wins)
      for (int i = start.decl.interfaces.size - 1; i >= 0; i--) {
        var isym = resolve_class_symbol(start.decl.interfaces.get(i));

        if (isym != null) {
          if (!search_signals && isym.methods.has_key(name))  return isym.methods[name];

          if (search_signals && isym.signals.has_key(name))  return isym.signals[name];
          var found = find_in_hierarchy(isym, name, search_signals, seen);

          if (found != null) return found;
        }
      }

      var sup = resolve_class_symbol(start.decl.super_class);
      if (sup != null) {
        if (!search_signals && sup.methods.has_key(name))  return sup.methods[name];

        if (search_signals && sup.signals.has_key(name))  return sup.signals[name];
        return find_in_hierarchy(sup, name, search_signals, seen);
      }
      return null;
    }




    public void analyze (Ir.Program prog) throws Error {
      this.current_program = prog;
      this.seen_rest_params.clear();

      // Pass 1: Register external VAPIs, classes, modules, methods, construct blocks, and .rbs overlays
      run_pass_one(prog);

      // Pass 1.2: Synthesize inherited superclass constructors when a subclass omits `initialize`
      synthesize_inherited_constructors();

      // Pass 2: Infer variables, call-site params, @ivars, construct blocks, and implicit returns
      run_pass_two(prog);

      // Pass 2.5: Iteratively settle unannotated return types, splat/array widening, and block delegates
      run_pass_two_point_five(prog);

      // Pass 3: Deduplicate block delegates, resolve virtual/override/new modifiers, and finalize unknowns
      deduplicate_block_delegates(prog);
      resolve_inheritance_modifiers();
      finalize_unknowns();
      validate_program(prog);
    }

    
    private int pending_block_id = 0;

    internal string canonical_block_delegate_name (Gee.List<RbType> param_types, RbType ret_t) {
      var sig_parts = new Gee.ArrayList<string> ();
      foreach (var pt in param_types) {
        var vtype = pt.to_vala_type();
        var clean = vtype.replace(".", "_").replace("<", "_").replace(">", "")
                         .replace("?", "_opt").replace(" ", "").replace(",", "_");
        sig_parts.add(clean);
      }
      var ret_clean = ret_t.to_vala_type().replace(".", "_").replace("<", "_").replace(">", "")
                           .replace("?", "_opt").replace(" ", "").replace(",", "_");
      sig_parts.add(ret_clean);
      return @"R2VBlock_$(string.joinv ("_", sig_parts.to_array ()))";
    }

    internal void refine_block_delegate_from_call (Ir.MethodDecl del_decl, Gee.List<Ir.Expr> call_args, bool is_stmt, RbType? expected_ret = null) {
      if (del_decl.return_explicit) return;

      // 1. Infer / widen delegate parameter types from `block.call(a, b)` or `yield(a, b)`
      for (int i = 0; i < call_args.size; i++) {
        var arg_t = call_args.get(i).inferred_type;
        if (arg_t == null || arg_t.kind == TypeKind.UNKNOWN) continue;

        if (i >= del_decl.params.size) {
          var dp = new Ir.ParamDecl();
          dp.name = @"a$i";
          dp.rb_type = arg_t.copy();
          dp.is_explicit = true;
          del_decl.params.add(dp);
        } else {
          del_decl.params.get(i).rb_type = RbType.unify(del_decl.params.get(i).rb_type, arg_t);
        }
      }

      // 2. Infer / widen delegate return type from expression vs statement usage
      if (expected_ret != null && expected_ret.kind != TypeKind.UNKNOWN) {
        del_decl.return_type = expected_ret.copy();
      } else if (!is_stmt && del_decl.return_type.kind == TypeKind.VOID) {
        // Leave as UNKNOWN during Pass 2/2.5 so caller blocks (`foo { next [] }`) can narrow it;
        // `deduplicate_block_delegates` promotes any remaining UNKNOWN return type to `RbValue`.
        del_decl.return_type = RbType.unknown();
      }
    }


    private void deduplicate_block_delegates (Ir.Program program) {
      var canonical_map = new Gee.HashMap<string, Ir.MethodDecl> ();
      var rename_map = new Gee.HashMap<string, string> ();

      var kept_top = new Gee.ArrayList<Ir.MethodDecl> ();
      foreach (var gm in program.top_level_methods) {
      if (!gm.is_delegate || gm.delegate_type_name == null || !gm.delegate_type_name.has_prefix("R2VBlock__pending_")) {
        if (gm.is_delegate && gm.delegate_type_name != null) {
          canonical_map[gm.delegate_type_name] = gm;
        }
        kept_top.add(gm);
        continue;
      }


        // Default any still-UNKNOWN delegate params to RbValue
        var ptypes = new Gee.ArrayList<RbType> ();
        foreach (var dp in gm.params) {
          if (dp.rb_type.kind == TypeKind.UNKNOWN) dp.rb_type = RbType.dyn();
          ptypes.add(dp.rb_type);
        }
        /*if (gm.return_type.kind == TypeKind.UNKNOWN) {
          gm.return_type = new RbType(TypeKind.VOID);
        }*/
        if (gm.return_type.kind == TypeKind.UNKNOWN) {
          gm.return_type = RbType.dyn();
        }

        var old_name = gm.delegate_type_name;
        var canon = canonical_block_delegate_name(ptypes, gm.return_type);

        if (canonical_map.has_key(canon)) {
          rename_map[old_name] = canon;
          symtab.delegates.unset(old_name);
        } else {
          gm.name = canon;
          gm.delegate_type_name = canon;
          canonical_map[canon] = gm;
          rename_map[old_name] = canon;
          symtab.delegates.unset(old_name);
          symtab.delegates[canon] = gm;
          if (gm.namespace_name != null && gm.namespace_name.length > 0) {
            symtab.delegates[@"$(gm.namespace_name).$canon"] = gm;
          }
          kept_top.add(gm);
        }
      }
      program.top_level_methods = kept_top;

      // Update any method `&block` parameter referencing a renamed pending delegate
      foreach (var gm in program.top_level_methods) {
        foreach (var p in gm.params) {
          if (p.rb_type.kind == TypeKind.DELEGATE && p.rb_type.class_name != null &&
              rename_map.has_key(p.rb_type.class_name)) {
            p.rb_type.class_name = rename_map[p.rb_type.class_name];
          }
        }
      }
      foreach (var cls in program.classes) {
        if (cls.is_external) continue;
        foreach (var m in cls.methods) {
          foreach (var p in m.params) {
            if (p.rb_type.kind == TypeKind.DELEGATE && p.rb_type.class_name != null &&
                rename_map.has_key(p.rb_type.class_name)) {
              p.rb_type.class_name = rename_map[p.rb_type.class_name];
            }
          }
        }
      }
    }
    

    private void synthesize_block_delegate (Ir.MethodDecl m, Ir.Program program, string? ns = null) {
      if (m.is_external || m.is_delegate || m.block_param_name == null) return;

      Ir.ParamDecl? bp = null;
      foreach (var p in m.params) {
        if (p.name == m.block_param_name) {
          bp = p;
          break;
        }
      }
      if (bp == null) return;

      // Skip if user already specified an explicit delegate type (e.g. `# @param &block [FileBlockHandler?]`)
      if (bp.rb_type.kind == TypeKind.DELEGATE ||
          (bp.rb_type.kind == TypeKind.CLASS && bp.rb_type.class_name != null)) {
        return;
      }

      bool has_explicit_yield = (m.yield_params.size > 0 || m.yield_return_type != null);

      var ret_t = qualify_rb_type((m.yield_return_type != null && m.yield_return_type.kind != TypeKind.UNKNOWN)
                                  ? m.yield_return_type
                                  : new RbType(TypeKind.VOID));

      var sig_parts = new Gee.ArrayList<string> ();
      for (int i = 0; i < m.yield_params.size; i++) {
        var yp = qualify_rb_type(m.yield_params.get(i));
        m.yield_params.set(i, yp);
        var vtype = yp.to_vala_type();
        var clean = vtype.replace(".", "_").replace("<", "_").replace(">", "")
                         .replace("?", "_opt").replace(" ", "").replace(",", "_");
        sig_parts.add(clean);
      }
      var ret_clean = ret_t.to_vala_type().replace(".", "_").replace("<", "_").replace(">", "")
                           .replace("?", "_opt").replace(" ", "").replace(",", "_");
      sig_parts.add(ret_clean);

      string del_name = has_explicit_yield
                        ? @"R2VBlock_$(string.joinv ("_", sig_parts.to_array ()))"
                        : @"R2VBlock__pending_$(pending_block_id++)";

      if (!symtab.delegates.has_key(del_name)) {
        var del_decl = new Ir.MethodDecl();
        del_decl.name = del_name;
        del_decl.namespace_name = m.namespace_name ?? ns;
        del_decl.is_delegate = true;
        del_decl.delegate_type_name = del_name;
        del_decl.return_explicit = has_explicit_yield;
        del_decl.return_type = ret_t;
        del_decl.can_throw = !has_explicit_yield;


        for (int i = 0; i < m.yield_params.size; i++) {
          var dp = new Ir.ParamDecl();
          dp.name = @"a$i";
          dp.rb_type = m.yield_params.get(i);
          dp.is_explicit = true;
          del_decl.params.add(dp);
        }

        symtab.delegates[del_name] = del_decl;
        if (del_decl.namespace_name != null && del_decl.namespace_name.length > 0) {
          symtab.delegates[@"$(del_decl.namespace_name).$del_name"] = del_decl;
        }
        program.top_level_methods.add(del_decl);
      }

      bp.rb_type = new RbType(TypeKind.DELEGATE, del_name);
      bp.rb_type.is_nullable = true;
      bp.is_explicit = true;
      if (bp.default_value == null) {
        bp.default_value = new Ir.LiteralExpr(new RbType(TypeKind.NIL), "null");
      }
    }



    private void resolve_inheritance_modifiers () {
      foreach (var csym in symtab.classes.values) {
        if (csym.is_struct || csym.is_enum) {
          foreach (var m in csym.decl.methods) {
            m.is_virtual = false;
            m.is_override = false;
            m.is_new_slot = false;
          }
          continue;
        }

        foreach (var m in csym.decl.methods) {

          if (csym.decl.is_external) continue;

          if (m.is_external || m.is_delegate) continue;

          // Explicit `# @override` always forces `override`
          if (m.is_override) {
            m.is_virtual = false;
            m.is_new_slot = false;
            continue;
          }

          // Constructors are never virtual/override/new in Vala
          if (m.is_constructor) {
            m.is_virtual = false;
            m.is_override = false;
            m.is_new_slot = false;
            continue;
          }

          // Static methods cannot be virtual/override, but if an ancestor has an instance
          // or static member with the same name (e.g., `File.read` hiding `IO#read`),
          // Vala requires mangling to avoid hiding warnings.
          if (m.is_static) {
            m.is_virtual = false;
            m.is_override = false;
            m.is_new_slot = false;
            bool collides_with_instance = csym.methods.has_key(m.name) ||
                                          (find_ancestor_method(csym, m.name) != null);

            if (collides_with_instance) {
              m.emit_name = @"_rb_static_$(m.name)";
            }
            continue;
          }

          // Check both ancestor methods and ancestor GObject signals
          var anc_sig = find_ancestor_signal(csym, m.name);
          var anc_meth = find_ancestor_method(csym, m.name);
          var ancestor = (anc_meth != null && (anc_meth.is_virtual || anc_meth.is_abstract || anc_meth.is_override || !anc_meth.is_external))
                         ? anc_meth
                         : (anc_sig ?? anc_meth);

          if (ancestor == null) {
            m.is_virtual = !m.is_signal || (m.body != null && m.body.statements.size > 0);
            m.is_override = false;
            m.is_new_slot = has_external_ancestor_method(csym, m.name);
          }
          else {
            bool from_iface = (ancestor.declaring_class != null &&
                               symtab.classes.has_key(ancestor.declaring_class) &&
                               symtab.classes[ancestor.declaring_class].decl.is_interface);
            if (from_iface) {
              m.is_virtual = true;
              m.is_override = false;
              m.is_new_slot = false;
            }
            else if (signatures_match(ancestor, m)) {
              bool can_override = !ancestor.is_external || ancestor.is_virtual || ancestor.is_abstract || ancestor.is_override;
              if (can_override) {
                ancestor.is_virtual = true;
                m.is_virtual = false;
                m.is_override = true;
                m.is_new_slot = false;
              }
              else {
                // Ancestor method is external and non-virtual (e.g. GLib.Object.get): hide with `new`
                m.is_virtual = true;
                m.is_override = false;
                m.is_new_slot = true;
              }
            }
            else {
              m.is_virtual = true;
              m.is_override = false;
              m.is_new_slot = true;
            }
          }

          if (m.is_signal) {
            m.is_virtual = (m.body != null && m.body.statements.size > 0);
          }
        }
      }
    }


    private bool has_external_ancestor_method (ClassSymbol? csym, string mname) {
      if (csym == null) return false;
      var cur_name = csym.decl.super_class;
      var visited = new Gee.HashSet<string> ();
      var sane = sanitize_rb_ident(mname);

      while (cur_name != null && !visited.contains(cur_name)) {
        visited.add(cur_name);
        if (!symtab.classes.has_key(cur_name)) break;
        var sup = symtab.classes[cur_name];
        if (sup.methods.has_key(mname) || sup.methods.has_key(sane)) {
          return true;
        }
        cur_name = sup.decl.super_class;
      }
      return false;
    }


    private bool signatures_match (Ir.MethodDecl base_m, Ir.MethodDecl sub_m) {
      if (base_m.params.size != sub_m.params.size) return false;

      if (!types_equal(base_m.return_type, sub_m.return_type))  return false;

      for (int i = 0; i < base_m.params.size; i++) {
        if (!types_equal(base_m.params.get(i).rb_type, sub_m.params.get(i).rb_type)) {
          return false;
        }
      }
      return true;
    }
    
     private Ir.MethodDecl? resolve_delegate (string? raw_name) {
       if (raw_name == null) return null;
       var name = raw_name.strip();
       if (name.has_prefix("unowned ")) name = name.substring(8).strip();
       if (name.has_suffix("?")) name = name.substring(0, name.length - 1);
       int lt = name.index_of("<");
       if (lt > 0) name = name.substring(0, lt).strip();
       if (symtab.delegates.has_key(name)) return symtab.delegates[name];

       if (!name.contains(".")) {
         var suffix = @".$name";
         foreach (var entry in symtab.delegates.entries) {
           if (entry.key.has_suffix(suffix)) {
             return entry.value;
           }
         }
       }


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
    

    private bool types_equal (RbType a, RbType b) {
      if (a.kind != b.kind) return false;

      if (a.is_nullable != b.is_nullable) return false;

      if (a.class_name != b.class_name) {
        var ca = (a.class_name != null) ? resolve_class_symbol(a.class_name) : null;
        var cb = (b.class_name != null) ? resolve_class_symbol(b.class_name) : null;
        if (ca == null || ca != cb) return false;
      }

      if (a.type_args.size != b.type_args.size) return false;

      for (int i = 0; i < a.type_args.size; i++) {
        if (!types_equal(a.type_args.get(i), b.type_args.get(i))) {
          return false;
        }
      }
      return true;
    }

    
    private void propagate_expected_type (Ir.Expr? expr, RbType? expected_t) {
      if (expr == null || expected_t == null ||
          expected_t.kind == TypeKind.UNKNOWN || expected_t.kind == TypeKind.DYNAMIC) {
        return;
      }

     if (expr is Ir.ArrayExpr) {
       var arr = (Ir.ArrayExpr) expr;
       if (arr.elements.size == 0 && expected_t.kind == TypeKind.ARRAY && expected_t.type_args.size > 0) {
         arr.inferred_type = expected_t.copy();
         arr.inferred_type.is_nullable = false;
       }
       return;
     }

     if (expr is Ir.HashExpr) {
       var h = (Ir.HashExpr) expr;
       if (h.entries.size == 0 && expected_t.kind == TypeKind.HASH && expected_t.type_args.size >= 2) {
         h.inferred_type = expected_t.copy();
         h.inferred_type.is_nullable = false;
       }
       return;
     }

   if (expr is Ir.BinaryExpr) {
     var bin = (Ir.BinaryExpr) expr;
     if (bin.op == "||" || bin.op == "&&") {
       propagate_expected_type(bin.left, expected_t);
       propagate_expected_type(bin.right, expected_t);
       bin.inferred_type = RbType.unify(bin.left.inferred_type, bin.right.inferred_type);
     }
     return;
   }


      if (expr is Ir.TernaryExpr) {
        var tern = (Ir.TernaryExpr) expr;
        propagate_expected_type(tern.true_expr, expected_t);
        propagate_expected_type(tern.false_expr, expected_t);
        tern.inferred_type = RbType.unify(tern.true_expr.inferred_type, tern.false_expr.inferred_type);
      }
    }

    
    private Ir.StructInitExpr? try_lower_struct_literal (Ir.Expr val_expr, RbType? expected_t) {
      if (expected_t == null || expected_t.kind != TypeKind.CLASS || expected_t.class_name == null) {
        return null;
      }

      var csym = resolve_class_symbol(expected_t.class_name);
      if (csym == null || !csym.is_struct) return null;

      string struct_qname = (csym.decl.namespace_name != null && csym.decl.namespace_name.length > 0 && !csym.decl.name.contains("."))
                            ? @"$(csym.decl.namespace_name).$(csym.decl.name)"
                            : csym.decl.name;

      // 1. Hash literal `{field: val, ...}` -> `StructName () { field = val, ... }`
      if (val_expr is Ir.HashExpr) {
        var h = (Ir.HashExpr) val_expr;
        var sinit = new Ir.StructInitExpr(struct_qname);
        foreach (var entry in h.entries) {
          string? fname = null;
          if (entry.key is Ir.LiteralExpr) {
            fname = ((Ir.LiteralExpr) entry.key).raw_value.replace("\"", "");
          } else if (entry.key is Ir.VarRefExpr) {
            fname = ((Ir.VarRefExpr) entry.key).name;
          }
            if (fname != null && fname.length > 0) {
              var rhs = (entry.value is Ir.KeywordArgExpr) ? ((Ir.KeywordArgExpr) entry.value).value : entry.value;
              rhs.cast_to = null;
              RbType? target_ft = csym.properties.has_key(fname)
                                  ? csym.properties[fname].rb_type
                                  : (csym.fields.has_key(fname) ? csym.fields[fname].rb_type : null);
              if (target_ft != null && needs_cast(rhs.inferred_type, target_ft)) {
                rhs.cast_to = target_ft;
              }
              sinit.field_values[fname] = rhs;
            }

          
        }
        return sinit;
      }

      // 2. Array literal `[val0, val1, ...]` or `[val0, named: val1]` -> `StructName () { ... }`
      if (val_expr is Ir.ArrayExpr) {
        var arr = (Ir.ArrayExpr) val_expr;
        var sinit = new Ir.StructInitExpr(struct_qname);
        int member_count = (csym.decl.properties.size > 0) ? csym.decl.properties.size : csym.decl.fields.size;
        int pos_idx = 0;

        for (int i = 0; i < arr.elements.size; i++) {
          var el = arr.elements.get(i);
          if (el is Ir.KeywordArgExpr) {
            var kw = (Ir.KeywordArgExpr) el;
            kw.value.cast_to = null;
            RbType? target_ft = csym.properties.has_key(kw.key)
                                ? csym.properties[kw.key].rb_type
                                : (csym.fields.has_key(kw.key) ? csym.fields[kw.key].rb_type : null);
            if (target_ft != null && needs_cast(kw.value.inferred_type, target_ft)) {
              kw.value.cast_to = target_ft;
            }
            sinit.field_values[kw.key] = kw.value;
          } else if (el is Ir.HashExpr && i == arr.elements.size - 1) {
            var th = (Ir.HashExpr) el;
            foreach (var entry in th.entries) {
              string? fname = null;
              if (entry.key is Ir.LiteralExpr) {
                fname = ((Ir.LiteralExpr) entry.key).raw_value.replace("\"", "");
              } else if (entry.key is Ir.VarRefExpr) {
                fname = ((Ir.VarRefExpr) entry.key).name;
              }
              if (fname != null && fname.length > 0) {
                var rhs = (entry.value is Ir.KeywordArgExpr) ? ((Ir.KeywordArgExpr) entry.value).value : entry.value;
                rhs.cast_to = null;
                RbType? target_ft = csym.properties.has_key(fname)
                                    ? csym.properties[fname].rb_type
                                    : (csym.fields.has_key(fname) ? csym.fields[fname].rb_type : null);
                if (target_ft != null && needs_cast(rhs.inferred_type, target_ft)) {
                  rhs.cast_to = target_ft;
                }
                sinit.field_values[fname] = rhs;
              }
            }
          } else if (pos_idx < member_count) {
            string mname = (csym.decl.properties.size > 0)
                           ? csym.decl.properties.get(pos_idx).name
                           : csym.decl.fields.get(pos_idx).name;
            RbType mtype = (csym.decl.properties.size > 0)
                           ? csym.decl.properties.get(pos_idx).rb_type
                           : csym.decl.fields.get(pos_idx).rb_type;
            el.cast_to = null;
            if (needs_cast(el.inferred_type, mtype)) {
              el.cast_to = mtype;
            }
            sinit.field_values[mname] = el;
            pos_idx++;
          }
        }
        return sinit;
      }


      return null;
    }

    

    // =========================================================================
    // PASS 1: Register classes, merge reopened classes, index method signatures
    // =========================================================================
    private void run_pass_one (Ir.Program program) {
      // 1. Introspect external `.vapi` packages first so external classes & properties are available
      VapiLoader.load_packages_into(program.packages, symtab);
      
      vapi_pass_started = true;

      if (program.is_entry_file && program.main_stmts.size > 0 && !symtab.classes.has_key("R2VMain")) {
         var main_decl = new Ir.ClassDecl();
         main_decl.name = "R2VMain";
         main_decl.is_gobject = true;
         symtab.classes["R2VMain"] = new ClassSymbol(main_decl);
      }
      
      // 2. Register all top-level Ruby methods and `# @method` external declarations
      foreach (var gm in program.top_level_methods) {
        symtab.global_methods[gm.name] = gm;

        if (gm.is_delegate && gm.delegate_type_name != null) {
          symtab.delegates[gm.delegate_type_name] = gm;

          if (gm.namespace_name != null && gm.namespace_name.length > 0) {
            symtab.delegates[@"$(gm.namespace_name).$(gm.delegate_type_name)"] = gm;
          }
        }
      }
      
      

      foreach (var cls in program.classes) {
                var method_counts = new Gee.HashMap<string, int> ();
        foreach (var m in cls.methods) {
          if (m.is_property_accessor || m.is_constructor) continue;
          var base_sym = sanitize_rb_ident(m.name);
          var key = @"$(m.is_static ? "S:" : "I:")$base_sym";
          if (method_counts.has_key(key)) {
            int idx = method_counts[key];
            method_counts[key] = idx + 1;
            m.emit_name = @"$(base_sym)_$idx";
          } else {
            method_counts[key] = 1;
          }
        }

        foreach (var m in cls.methods) {
          m.declaring_class = cls.name;

          if (m.is_delegate && m.delegate_type_name != null) {
            symtab.delegates[m.delegate_type_name] = m;
            symtab.delegates[@"$(cls.name).$(m.delegate_type_name)"] = m;
          }
          
          

        }
      }


      // 3. Register and merge Ruby-defined classes (supporting open-class reopening)
      var merged_classes = new Gee.ArrayList<Ir.ClassDecl> ();

      foreach (var cls in program.classes) {
        if (symtab.classes.has_key(cls.name) && !symtab.classes[cls.name].decl.is_external) {
          var existing = symtab.classes[cls.name];
          // ...


          if (cls.super_class != null) existing.decl.super_class = cls.super_class;

          if (cls.is_gobject) existing.decl.is_gobject = true;

          foreach (var p in cls.properties) {
            existing.properties[p.name] = p;
            existing.decl.properties.add(p);
          }

          foreach (var f in cls.fields) {
            existing.fields[f.name] = f;
            existing.decl.fields.add(f);
          }

          foreach (var m in cls.methods) {
            m.declaring_class = cls.name;


            if (m.is_static) {
              existing.static_methods[m.name] = m;
            }
            else {
              existing.methods[m.name] = m;
            }
            existing.decl.methods.add(m);

            if (m.is_signal) {
              existing.signals[m.name] = m;
            }

            if (m.is_delegate && m.delegate_type_name != null) {
              symtab.delegates[m.delegate_type_name] = m;
              symtab.delegates[@"$(cls.name).$(m.delegate_type_name)"] = m;
            }
          }
          existing.decl.inline_vala_blocks.add_all(cls.inline_vala_blocks);
        }
        else {
          var csym = new ClassSymbol(cls);
          foreach (var p in cls.properties) csym.properties[p.name] = p;
          foreach (var f in cls.fields) csym.fields[f.name] = f;


          foreach (var m in cls.methods) {
            if (m.is_static) {
              csym.static_methods[m.name] = m;
            }
            else {
              csym.methods[m.name] = m;
            }

            if (m.is_signal) {
              csym.signals[m.name] = m;
            }

            if (m.is_delegate && m.delegate_type_name != null) {
              symtab.delegates[m.delegate_type_name] = m;
              symtab.delegates[@"$(cls.name).$(m.delegate_type_name)"] = m;
            }
           
           
            
      var base_prop_name = m.name.has_suffix("=") ? m.name.substring(0, m.name.length - 1) : m.name;
      if (m.is_property_accessor) {
        Ir.PropertyDecl prop;
        if (csym.properties.has_key(base_prop_name)) {
          prop = csym.properties[base_prop_name];
        }
        else {
          prop = new Ir.PropertyDecl();
          prop.name = base_prop_name;
          prop.rb_type = RbType.unknown();
          csym.properties[base_prop_name] = prop;
          cls.properties.add(prop);
        }

        if (m.is_setter) {
          prop.has_setter = true;
          if (m.params.size > 0 && m.params[0].rb_type.kind != TypeKind.UNKNOWN) {
            prop.rb_type = RbType.unify(prop.rb_type, m.params[0].rb_type);
          }
        }
        else {
          prop.has_getter = true;
          if (m.return_type.kind != TypeKind.UNKNOWN) {
            prop.rb_type = RbType.unify(prop.rb_type, m.return_type);
          }
        }
      }

          }

          symtab.classes[cls.name] = csym;
          // In run_pass_one when registering a new ClassSymbol:

          if (cls.namespace_name != null && cls.namespace_name.length > 0) {
            var full_qname = @"$(cls.namespace_name).$(cls.name)";
            symtab.classes[full_qname] = csym;
          }

          merged_classes.add(cls);
        }
      }
      program.classes = merged_classes;
      
      // 4. Propagate interface properties into implementing classes
      foreach (var cls in program.classes) {
        if (cls.is_interface) continue;
        var csym = symtab.classes[cls.name];
        var iface_q = new Gee.ArrayList<string> ();
        iface_q.add_all(cls.interfaces);
        int qi = 0;

        while (qi < iface_q.size) {
          var iname = iface_q.get(qi++);
          var isym = resolve_class_symbol(iname);
          if (isym == null) continue;

          foreach (var prereq in isym.decl.interfaces) {
            if (!iface_q.contains(prereq)) iface_q.add(prereq);
          }
          if (!isym.is_interface) continue;

          foreach (var iprop in isym.properties.values) {
            bool already_in_class_or_super = csym.properties.has_key(iprop.name);
            var sup_name = cls.super_class;
            while (!already_in_class_or_super && sup_name != null) {
              var sup_sym = resolve_class_symbol(sup_name);
              if (sup_sym == null) break;
              if (sup_sym.properties.has_key(iprop.name)) {
                already_in_class_or_super = true;
              }
              sup_name = sup_sym.decl.super_class;
            }

            if (!already_in_class_or_super) {
              var impl_prop = new Ir.PropertyDecl();
              impl_prop.name = iprop.name;
              impl_prop.rb_type = iprop.rb_type.copy();
              impl_prop.has_getter = iprop.has_getter;
              impl_prop.has_setter = iprop.has_setter;
              cls.properties.add(impl_prop);
              csym.properties[impl_prop.name] = impl_prop;
            }
          

          }
        }
      }
      
      foreach (var cls in program.classes) {
       if (cls.is_external || cls.is_interface || cls.is_struct) continue;
       bool needs_gobject = (cls.instance_construct_block != null ||
                             cls.class_construct_block != null ||
                             cls.static_construct_block != null);
       if (!needs_gobject) {
         foreach (var m in cls.methods) {
           if (m.is_signal || m.is_property_accessor) { needs_gobject = true; break; }
         }
       }
       if (needs_gobject && !cls.is_gobject && cls.super_class == null) {
         cls.is_gobject = true;
         stderr.printf(@"$(current_program.file_path): warning: class `$(cls.name)` auto-promoted from TypeInstance to GLib.Object\n");
       }
     }


      // synthetic delegate / blocks
      foreach (var gm in program.top_level_methods) {
        synthesize_block_delegate(gm, program, gm.namespace_name);
      }
      foreach (var cls in program.classes) {
        if (cls.is_external) continue;
        foreach (var m in cls.methods) {
          synthesize_block_delegate(m, program, cls.namespace_name);
        }
      }


      
   // 5. Overlay companion `.rbs` header files for uncompiled `.rb` source files
   foreach (var rb_path in program.loaded_files) {
     if (rb_path.has_suffix(".rb")) {
       var rbs_path = rb_path.substring(0, rb_path.length - 3) + ".rbs";
       RbsLoader.load_rbs_file(rbs_path, symtab);

       // Also check Ruby's standard `sig/<stem>.rbs` directory convention
       var dir = GLib.Path.get_dirname(rb_path);
       var base_name = GLib.Path.get_basename(rb_path);
       var sig_rbs = GLib.Path.build_filename(dir, "sig", base_name.substring(0, base_name.length - 3) + ".rbs");
       RbsLoader.load_rbs_file(sig_rbs, symtab);
     }
   }


    }

    // =========================================================================
    // PASS 1.2: Synthesize inherited constructors for subclasses omitting initialize
    // =========================================================================
    private void synthesize_inherited_constructors () {
      var sorted_classes = get_sorted_classes();

      foreach (var csym in sorted_classes) {
        if (csym.decl.is_external || csym.decl.is_interface || csym.decl.is_struct || csym.decl.is_enum) continue;
        if (csym.decl.super_class == null) continue;

        bool has_default_ctor = false;
        foreach (var m in csym.decl.methods) {
          if (m.is_constructor && (m.name == "initialize" || m.emit_name == null || m.emit_name == "initialize")) {
            has_default_ctor = true;
            break;
          }
        }

        if (has_default_ctor) continue;

        var sup_csym = resolve_class_symbol(csym.decl.super_class);
        if (sup_csym == null || sup_csym.decl.is_external) continue;

        foreach (var sctor in sup_csym.decl.methods) {
          if (!sctor.is_constructor) continue;
          var fctor = new Ir.MethodDecl();
          fctor.name = sctor.name;
          fctor.emit_name = sctor.emit_name;
          fctor.is_constructor = true;
          fctor.can_throw = sctor.can_throw;
          fctor.body = new Ir.Block();

          var sup_call = new Ir.SuperExpr();
          if (sctor.emit_name != null) {
            sup_call.named_ctor_name = sctor.emit_name;
          }
          foreach (var sp in sctor.params) {
            var fp = new Ir.ParamDecl();
            fp.name = sp.name;
            fp.rb_type = sp.rb_type.copy();
            fp.is_explicit = sp.is_explicit;
            fp.default_value = sp.default_value;
            fp.direction = sp.direction;
            fctor.params.add(fp);

            var arg_ref = new Ir.VarRefExpr();
            arg_ref.name = sp.name;
            arg_ref.kind = Ir.AssignTargetKind.LOCAL;
            arg_ref.inferred_type = sp.rb_type.copy();
            sup_call.args.add(arg_ref);
          }

          var estmt = new Ir.ExprStmt();
          estmt.expr = sup_call;
          fctor.body.statements.add(estmt);
          csym.decl.methods.add(fctor);
          csym.methods[fctor.name] = fctor;
        }
      }
    }

    // =========================================================================
    // PASS 2: Infer variables, call-site params, @ivars, and implicit returns
    // =========================================================================
    private void run_pass_two (Ir.Program program) throws Error {
      var sorted_classes = get_sorted_classes();

      // 1. Top-level call-site propagation first, then initial method & construct block bodies
      analyze_stmt_list(program.main_stmts, new Scope(null), false);
      analyze_all_methods(sorted_classes, program.top_level_methods);
    }
    
    private string loc_prefix (Ir.Node? node) {
      var file = (node != null ? node.source_file : null) ?? (current_program != null ? current_program.file_path : null) ?? "<eval>";
      int ln = (node != null && node.line > 0) ? node.line : 1;
      return @"$file:$ln";
    }

    private bool satisfies_type_hierarchy (ClassSymbol csym, string target_type) {
      var clean_target = target_type.strip();
      int lt = clean_target.index_of("<");
      if (lt > 0) clean_target = clean_target.substring(0, lt).strip();
      if (clean_target == "RubyRuntime.BasicObject" || clean_target == "BasicObject") return true;
      if ((clean_target == "GLib.Object" || clean_target == "Object") && csym.decl.is_gobject) return true;

      var visited = new Gee.HashSet<string> ();
      var queue = new Gee.ArrayList<ClassSymbol> ();
      queue.add(csym);

      while (queue.size > 0) {
        var cur = queue.remove_at(0);
        if (cur.decl.name == clean_target || cur.full_name == clean_target ||
            cur.full_name.has_suffix(@".$clean_target")) {
          return true;
        }
        if (visited.contains(cur.full_name)) continue;
        visited.add(cur.full_name);

        if (cur.decl.super_class != null) {
          var sup = resolve_class_symbol(cur.decl.super_class);
          if (sup != null) queue.add(sup);
          else if (cur.decl.super_class == clean_target || cur.decl.super_class.has_suffix(@".$clean_target")) return true;
        }
        foreach (var iface in cur.decl.interfaces) {
          var isym = resolve_class_symbol(iface);
          if (isym != null) queue.add(isym);
          else if (iface == clean_target || iface.has_suffix(@".$clean_target")) return true;
        }
      }
      return false;
    }

    private void validate_program (Ir.Program prog) throws Error {
      foreach (var csym in symtab.classes.values) {
        if (csym.decl.is_external || csym.decl.is_interface || csym.decl.is_enum) continue;

        // 1. Validate @pre-req satisfaction for all included interfaces
        foreach (var iface_name in csym.decl.interfaces) {
          var isym = resolve_class_symbol(iface_name);
          if (isym == null || !isym.decl.is_interface) continue;
          foreach (var prereq in isym.decl.interfaces) {
            var psym = resolve_class_symbol(prereq);
            if (psym != null && !psym.decl.is_interface && csym.decl.super_class != null) {
              var sup_sym = resolve_class_symbol(csym.decl.super_class);
              if (sup_sym != null && !satisfies_type_hierarchy(sup_sym, prereq) && !satisfies_type_hierarchy(psym, csym.decl.super_class)) {
                throw new GLib.IOError.INVALID_DATA(
                  @"$(loc_prefix(csym.decl)): conflict-error: class '(csym.decl.name)' inherits from '$(csym.decl.super_class)' which conflicts with '$(isym.decl.name)' prerequisite '$prereq'"
                );
              }
            }
          }
        }

                
        // 2. Validate methods (super calls + unreachable statements)
        foreach (var m in csym.decl.methods) {
          if (m.is_external || m.body == null) continue;
          validate_block(m.body, csym, m);
        }
      }

      foreach (var gm in prog.top_level_methods) {
        if (gm.is_external || gm.body == null) continue;
        validate_block(gm.body, null, gm);
      }

      foreach (var s in prog.main_stmts) {
        validate_stmt(s, null, null);
      }
    }

    private void validate_block (Ir.Block? block, ClassSymbol? csym, Ir.MethodDecl? m) throws Error {
      if (block == null) return;
      bool terminated = false;
      foreach (var s in block.statements) {
        if (terminated) {
          stderr.printf("%s: warning: statement is unreachable\n", loc_prefix(s));
          break;
        }
        validate_stmt(s, csym, m);
        if (s is Ir.ReturnStmt || s is Ir.RaiseStmt || s is Ir.NextStmt || s is Ir.BreakStmt || s is Ir.RetryStmt) {
          terminated = true;
        }
      }
    }

    private void validate_stmt (Ir.Stmt stmt, ClassSymbol? csym, Ir.MethodDecl? m) throws Error {
      if (stmt is Ir.ExprStmt) {
        validate_expr(((Ir.ExprStmt) stmt).expr, csym, m);
      } else if (stmt is Ir.AssignStmt) {
        validate_expr(((Ir.AssignStmt) stmt).value, csym, m);
      } else if (stmt is Ir.ReturnStmt) {
        var r = (Ir.ReturnStmt) stmt;
        if (r.value != null) validate_expr(r.value, csym, m);
      } else if (stmt is Ir.IfStmt) {
        var ifs = (Ir.IfStmt) stmt;
        validate_expr(ifs.condition, csym, m);
        validate_block(ifs.then_block, csym, m);
        validate_block(ifs.else_block, csym, m);
      } else if (stmt is Ir.WhileStmt) {
        var ws = (Ir.WhileStmt) stmt;
        validate_expr(ws.condition, csym, m);
        validate_block(ws.body, csym, m);
      } else if (stmt is Ir.ForStmt) {
        var fs = (Ir.ForStmt) stmt;
        validate_expr(fs.collection, csym, m);
        validate_block(fs.body, csym, m);
      } else if (stmt is Ir.CaseStmt) {
        var cs = (Ir.CaseStmt) stmt;
        if (cs.subject != null) validate_expr(cs.subject, csym, m);
        foreach (var br in cs.branches) {
          validate_block(br.body, csym, m);
        }
        validate_block(cs.else_block, csym, m);
      } else if (stmt is Ir.BeginRescueStmt) {
        var brs = (Ir.BeginRescueStmt) stmt;
        validate_block(brs.try_block, csym, m);
        foreach (var rc in brs.rescues) {
          validate_block(rc.body, csym, m);
        }
        validate_block(brs.ensure_block, csym, m);
      }
    }

    public string red   = "\x1b[31m";
    public string reset = "\x1b[0m"; 
    public string bold  = "\x1b[1m"; 
    
    private void validate_expr (Ir.Expr? expr, ClassSymbol? csym, Ir.MethodDecl? m) throws Error {
      if (expr == null) return;
      if (expr is Ir.SuperExpr) {
        if (csym == null || m == null) {
          throw new GLib.IOError.INVALID_DATA(@"$(loc_prefix(expr)): R2V compile-error: super called outside of method");
        }
        bool is_gobject_ctor = (m.name == "initialize" && csym.decl.is_gobject);
        bool is_ctor = (m.name == "initialize");
        bool has_super_method = is_ctor
          ? (csym.decl.super_class != null)
          : (csym.decl.super_class != null && find_in_hierarchy(csym, m.name, false) != null);
        if (!has_super_method) {
          throw new GLib.IOError.INVALID_DATA(
            @"$(loc_prefix(expr)): R2V compile-error: super: no superclass method '$(m.name)' for class '$(csym.decl.name)'"
          );
        }

        foreach (var a in ((Ir.SuperExpr) expr).args) {
          validate_expr(a, csym, m);
        }
      } else if (expr is Ir.CallExpr) {
        var call = (Ir.CallExpr) expr;
        validate_expr(call.receiver, csym, m);
        foreach (var a in call.args) {
          validate_expr(a, csym, m);
        }
        if (call.iterator_block != null) {
          validate_block(call.iterator_block, csym, m);
        }
      } else if (expr is Ir.LambdaExpr) {
        validate_block(((Ir.LambdaExpr) expr).body, csym, m);
      } else if (expr is Ir.BinaryExpr) {
        var be = (Ir.BinaryExpr) expr;
        validate_expr(be.left, csym, m);
        validate_expr(be.right, csym, m);
      } else if (expr is Ir.TernaryExpr) {
        var te = (Ir.TernaryExpr) expr;
        validate_expr(te.cond, csym, m);
        validate_expr(te.true_expr, csym, m);
        validate_expr(te.false_expr, csym, m);
      }
    }
    

    private void analyze_all_methods (Gee.List<ClassSymbol> sorted_classes, Gee.List<Ir.MethodDecl> top_methods) throws Error {
      foreach (var gm in top_methods) {
        analyze_method(gm);
      }

      foreach (var csym in sorted_classes) {
        if (csym.decl.is_external) continue;
        current_class = csym;

        if (csym.decl.static_construct_block != null) {
          analyze_block(csym.decl.static_construct_block, new Scope(), false);
        }
        if (csym.decl.class_construct_block != null) {
          analyze_block(csym.decl.class_construct_block, new Scope(), false);
        }
        if (csym.decl.instance_construct_block != null) {
          analyze_block(csym.decl.instance_construct_block, new Scope(), false);
        }

       foreach (var c in csym.decl.constants) {
         infer_expr(c.value, new Scope());
         if (!csym.decl.is_enum) {
           if (c.explicit_type != null && c.explicit_type.kind != TypeKind.UNKNOWN) {
             c.value.inferred_type = c.explicit_type.copy();
           }
         } else {
           //stderr.printf(@"ENUM: $(csym.full_name)\n");
           c.value.inferred_type = new RbType(TypeKind.CLASS, csym.full_name);
         }
       }

        foreach (var m in csym.decl.methods) {
          if (m.is_constructor) analyze_method(m);
        }

        foreach (var m in csym.decl.methods) {
          if (!m.is_constructor) analyze_method(m);
        }
        current_class = null;
      }
    }

    // =========================================================================
    // PASS 2.5: Settle unannotated return types, field/property types & blocks
    // =========================================================================
    private void run_pass_two_point_five (Ir.Program prog) throws Error {
      for (int iter = 0; iter < 5; iter++) {
        bool changed = false;

        foreach (var m in prog.top_level_methods) {
          if (!m.is_constructor && !m.is_external && !m.return_explicit && m.return_type.kind == TypeKind.UNKNOWN) {
            current_class = null;
            analyze_method(m);
            if (m.return_type.kind != TypeKind.UNKNOWN) changed = true;
          }
        }

        foreach (var cls in prog.classes) {
          var csym = symtab.classes[cls.name];
          foreach (var m in cls.methods) {
            if (!m.is_constructor && !m.is_external && !m.return_explicit && m.return_type.kind == TypeKind.UNKNOWN) {
              current_class = csym;
              analyze_method(m);
              current_class = null;
              if (m.return_type.kind != TypeKind.UNKNOWN) changed = true;
            }
          }
        }

        if (!changed) break;
      }

      // Re-run call-site propagation once so splat widening & resolved return types update call arguments
      foreach (var m in prog.top_level_methods) {
        if (!m.is_external) {
          current_class = null;
          analyze_method(m);
        }
      }

      foreach (var cls in prog.classes) {
        current_class = symtab.classes[cls.name];

        foreach (var m in cls.methods) {
          if (!m.is_external) analyze_method(m);
        }

        foreach (var f in cls.fields) {
          if (f.rb_type.kind == TypeKind.UNKNOWN) {
            f.rb_type = RbType.dyn();
          }
        }

        foreach (var prop in cls.properties) {
          var backing = "_" + prop.name;
          Ir.FieldDecl? matched_field = null;

          foreach (var f in cls.fields) {
            if (f.name == backing) {
              matched_field = f;
              break;
            }
          }

          if (matched_field != null) {
            prop.rb_type = matched_field.rb_type.copy();
          }
          else if (prop.rb_type.kind == TypeKind.UNKNOWN) {
            prop.rb_type = RbType.dyn();
          }
        }
        current_class = null;
      }

      // Finalize any still-empty arrays AFTER re-inference passes have settled
      foreach (var arr in pending_empty_arrays) {
        if (arr.inferred_type.type_args.size > 0 &&
            arr.inferred_type.type_args.get(0).kind == TypeKind.UNKNOWN) {
          arr.inferred_type.type_args.set(0, RbType.dyn());
        }
      }
      pending_empty_arrays.clear();

      analyze_stmt_list(prog.main_stmts, new Scope(null), false);

      // Re-sync methods whose unannotated block delegate return type resolved during main_stmts
      foreach (var m in prog.top_level_methods) {
        if (!m.is_external && m.block_param_name != null) {
          current_class = null;
          analyze_method(m);
        }
      }
      foreach (var cls in prog.classes) {
        if (cls.is_external) continue;
        current_class = symtab.classes[cls.name];
        foreach (var m in cls.methods) {
          if (!m.is_external && m.block_param_name != null) analyze_method(m);
        }
        current_class = null;
      }

      analyze_stmt_list(prog.main_stmts, new Scope(null), false);
    }

    internal Ir.MethodDecl? current_method = null;

    private Ir.MethodDecl? find_ancestor_signal(ClassSymbol ? csym, string signal_name) {
      if (csym == null) return null;
      return find_in_hierarchy(csym, signal_name, true);
    }


    private Ir.MethodDecl? find_ancestor_method (ClassSymbol? csym, string mname) {
      if (csym == null) return null;
      var cur_name = csym.decl.super_class;
      var visited = new Gee.HashSet<string> ();

      while (cur_name != null && !visited.contains(cur_name)) {
        visited.add(cur_name);
        if (!symtab.classes.has_key(cur_name)) break;
        var sup = symtab.classes[cur_name];

        if (sup.methods.has_key(mname)) {
          var cand = sup.methods[mname];
          if (sup.decl.is_external && !cand.is_virtual && !cand.is_abstract && !cand.is_override) {
            return null;
          }
          return cand;
        }
        cur_name = sup.decl.super_class;
      }

      // Also check implemented interfaces
      foreach (var iface in csym.decl.interfaces) {
        if (symtab.classes.has_key(iface)) {
          var isym = symtab.classes[iface];
          if (isym.methods.has_key(mname)) {
            var cand = isym.methods[mname];
            if (isym.decl.is_external && !cand.is_virtual && !cand.is_abstract && !cand.is_override) {
              return null;
            }
            return cand;
          }
        }
      }
      return null;
    }



    private void analyze_method (Ir.MethodDecl m) throws Error {
      if (m.is_external || m.is_delegate || m.body == null || (m.is_signal && m.body.statements.size == 0)) return;

      var prev_method = current_method;
      current_method = m;
      var prev_collected_ret = collected_return_type;
      collected_return_type = RbType.unknown();

      var scope = new Scope();

      foreach (var param in m.params) {
        if (param.is_explicit) {
          param.rb_type = qualify_rb_type(param.rb_type);
        }
        if (param.default_value != null) {
          var def_type = infer_expr(param.default_value, scope);
          if (param.is_explicit) {
            propagate_expected_type(param.default_value, param.rb_type);
          } else {
            param.rb_type = RbType.unify(param.rb_type, def_type);
          }
        }

        scope.define_or_unify(param.name, param.rb_type);
      }


      // 1. Inherit parameter types & return type from ancestor if overriding
      var ancestor = find_ancestor_method(current_class, m.name) ?? find_ancestor_signal(current_class, m.name);

      if (ancestor != null) {
        int pcount = int.min(m.params.size, ancestor.params.size);

        for (int i = 0; i < pcount; i++) {
          if (!m.params.get(i).is_explicit) {
            m.params.get(i).rb_type = ancestor.params.get(i).rb_type;
          }
        }

        if (!m.return_explicit && ancestor.return_type.kind != TypeKind.UNKNOWN) {
          m.return_type = ancestor.return_type;
        }
      }

      
      if (m.is_property_accessor && current_class != null) {
        var base_prop_name = m.name.has_suffix("=") ? m.name.substring(0, m.name.length - 1) : m.name;
        var prop = resolve_property(current_class.decl.name, base_prop_name);

        if (m.is_setter) {
          m.return_type = new RbType(TypeKind.VOID);
          if (prop != null && m.params.size > 0) {
            if (m.params[0].rb_type.kind != TypeKind.UNKNOWN) {
              prop.rb_type = RbType.unify(prop.rb_type, m.params[0].rb_type);
            }
            else if (prop.rb_type.kind != TypeKind.UNKNOWN) {
              m.params[0].rb_type = prop.rb_type.copy();
            }
          }
        }
        else if (prop != null && m.return_type.kind != TypeKind.UNKNOWN) {
          prop.rb_type = RbType.unify(prop.rb_type, m.return_type);
        }
      }


      // 2. Analyze method body
      bool is_setter_method = m.name.has_suffix("=") || m.name == "set";
      bool expect_tail_return = !m.is_constructor && !is_setter_method && (m.return_type.kind != TypeKind.VOID);
      analyze_block(m.body, scope, expect_tail_return);

      if (!m.is_constructor && !m.return_explicit && m.return_type.kind != TypeKind.VOID) {
        if (is_setter_method && collected_return_type.kind == TypeKind.UNKNOWN) {
          m.return_type = new RbType(TypeKind.VOID);
        }
        else {
          // Start with explicit `return` types; only unify `body.evaluated_type` when it's an actual value (not VOID from ReturnStmt)
          var combined = collected_return_type;

          if (m.body.evaluated_type.kind != TypeKind.VOID && m.body.evaluated_type.kind != TypeKind.UNKNOWN) {
            combined = RbType.unify(combined, m.body.evaluated_type);
          }
          m.return_type = RbType.unify(m.return_type, combined);

          if (m.return_type.kind == TypeKind.NIL) {
            m.return_type = new RbType(TypeKind.VOID);
          }
        }
      }



      scope.finalize_nil_locals();
      
      foreach (var param in m.params) {
        if (param.default_value != null &&
            (param.rb_type.kind == TypeKind.HASH || param.rb_type.kind == TypeKind.ARRAY)) {
          propagate_expected_type(param.default_value, param.rb_type);
        }
      }

      sync_returns_recursive(m.body, m);
      collected_return_type = prev_collected_ret;
      current_method = prev_method;
    }

    private void sync_returns_recursive (Ir.Block block, Ir.MethodDecl m, bool is_tail_block = true) throws Error {
      for (int i = 0; i < block.statements.size; i++) {
        var stmt = block.statements.get(i);
        bool is_last = is_tail_block && (i == block.statements.size - 1);

        if (stmt is Ir.ReturnStmt) {
          var ret = (Ir.ReturnStmt) stmt;

          if (ret.value != null) {
            if (m.return_type.kind == TypeKind.VOID &&
                ret.value.inferred_type.kind != TypeKind.VOID &&
                ret.value.inferred_type.kind != TypeKind.NIL) {
              var loc = (ret.line > 0) ? @"$(current_program.file_path):$(ret.line)" : current_program.file_path;
              throw new GLib.IOError.INVALID_DATA(
                @"$loc: R2V compile-error: cannot return a value from void method `$(m.name)`"
              );
            }
            ret.value.cast_to = null;
            if (needs_cast(ret.value.inferred_type, m.return_type)) {
              ret.value.cast_to = m.return_type;
            }
          }
        }
        else if (stmt is Ir.IfStmt) {
          var ifs = (Ir.IfStmt) stmt;
          sync_returns_recursive(ifs.then_block, m, is_last);

          if (ifs.else_block != null) {
            sync_returns_recursive(ifs.else_block, m, is_last);
          }
        }
        else if (stmt is Ir.CaseStmt) {
          var cs = (Ir.CaseStmt) stmt;

          foreach (var br in cs.branches) {
            sync_returns_recursive(br.body, m, is_last);
          }

          if (cs.else_block != null) {
            sync_returns_recursive(cs.else_block, m, is_last);
          }
        }
        else if (is_last && stmt is Ir.ExprStmt) {
          var estmt = (Ir.ExprStmt) stmt;
          bool should_return = !m.is_constructor && (m.return_type.kind != TypeKind.VOID);

          if (should_return && estmt.expr.inferred_type.kind != TypeKind.VOID) {
            estmt.is_implicit_return = true;
            estmt.expr.cast_to = null;

            if (needs_cast(estmt.expr.inferred_type, m.return_type)) {
              estmt.expr.cast_to = m.return_type;
            }
          }
          else {
            estmt.is_implicit_return = false;
          }
        }
      }
    }


/*    private void sync_tail_return (Ir.Block block, Ir.MethodDecl m) {
      if (block.statements.size == 0) return;

      bool should_return = !m.is_constructor && (m.return_type.kind != TypeKind.VOID);
      var tail = block.statements.get(block.statements.size - 1);

      if (tail is Ir.ExprStmt) {
        var estmt = (Ir.ExprStmt) tail;

        // Never emit `return` on a void-returning expression (e.g., `puts`, `.each`)
        if (should_return && estmt.expr.inferred_type.kind != TypeKind.VOID) {
          estmt.is_implicit_return = true;

          if (m.return_explicit && needs_cast(estmt.expr.inferred_type, m.return_type)) {
            estmt.expr.cast_to = m.return_type;
          }
        }
        else {
          estmt.is_implicit_return = false;
        }
      }
      else if (tail is Ir.IfStmt) {
        // Propagate tail return synchronization into both branches of a trailing if/else
        var ifs = (Ir.IfStmt) tail;
        sync_tail_return(ifs.then_block, m);

        if (ifs.else_block != null) {
          sync_tail_return(ifs.else_block, m);
        }
      }
    } */

    private static bool stmt_has_await (Ir.Stmt s) {
      if (s is Ir.ExprStmt && ((Ir.ExprStmt) s).expr is Ir.AwaitExpr) return true;
      if (s is Ir.AssignStmt && ((Ir.AssignStmt) s).value is Ir.AwaitExpr) return true;
      return false;
    }

    public void analyze_block (Ir.Block block, Scope scope, bool is_return_position) {
      var prev_yield = current_block_yield_type;

      bool has_await = false;
      foreach (var s in block.statements) {
        if (stmt_has_await(s)) {
          has_await = true;
          break;
        }
      }

      if (is_return_position && !has_await) current_block_yield_type = RbType.unknown();
      analyze_stmt_list(block.statements, scope, is_return_position && !has_await);

      if (has_await) {
        block.evaluated_type = new RbType(TypeKind.VOID);
      }
      else if (block.statements.size > 0) {
        var last = block.statements.get(block.statements.size - 1);

        if (last is Ir.ExprStmt) {
          block.evaluated_type = ((Ir.ExprStmt) last).expr.inferred_type;
        }
        else if (last is Ir.IfStmt) {
          var ifs = (Ir.IfStmt) last;
          var else_t = ifs.else_block != null ? ifs.else_block.evaluated_type : new RbType(TypeKind.NIL);
          block.evaluated_type = RbType.unify(ifs.then_block.evaluated_type, else_t);
        }
        else if (last is Ir.CaseStmt) {
          var cs = (Ir.CaseStmt) last;
          var acc = RbType.unknown();

          foreach (var br in cs.branches) {
            acc = RbType.unify(acc, br.body.evaluated_type);
          }

          if (cs.else_block != null) {
            acc = RbType.unify(acc, cs.else_block.evaluated_type);
          }
          else {
            acc = RbType.unify(acc, new RbType(TypeKind.NIL));
          }
          block.evaluated_type = acc;
        }
        else if (last is Ir.NextStmt) {
          var nxt = (Ir.NextStmt) last;
          block.evaluated_type = (nxt.value != null) ? nxt.value.inferred_type : new RbType(TypeKind.NIL);
        }
        else {
          block.evaluated_type = new RbType(TypeKind.VOID);
        }
      }
      else {
        block.evaluated_type = new RbType(TypeKind.VOID);
      }

      if (is_return_position && !has_await && current_block_yield_type != null && current_block_yield_type.kind != TypeKind.UNKNOWN) {
        block.evaluated_type = RbType.unify(block.evaluated_type, current_block_yield_type);
      }
      current_block_yield_type = prev_yield;
    }


    internal void analyze_lambda_body (Ir.LambdaExpr lam, Scope outer_scope) {
      var lam_scope = new Scope(outer_scope);

      foreach (var p in lam.params) {
        lam_scope.define_or_unify(p.name, p.rb_type);
      }
      analyze_block(lam.body, lam_scope, true);
      lam.return_type = lam.body.evaluated_type;
      sync_lambda_tail_return(lam);
    }

    private void sync_lambda_tail_return (Ir.LambdaExpr lam) {
      RbType? expected_ret = null;

      var tail_del = (lam.expected_param_type != null) ? resolve_delegate(lam.expected_param_type.class_name) : null;
      if (tail_del != null) {
        expected_ret = tail_del.return_type;
      }

      if (lam.inferred_type.kind == TypeKind.VOID) expected_ret = new RbType(TypeKind.VOID);

      sync_lambda_block_returns(lam.body, lam.return_type, expected_ret, true);
    }


    private void sync_lambda_block_returns (Ir.Block block, RbType inferred_ret, RbType? expected_ret, bool is_tail_block) {
      var stmts = block.statements;

      if (stmts.size == 0) return;

      var target_ret = (expected_ret != null && expected_ret.kind != TypeKind.UNKNOWN)
                       ? expected_ret
                       : inferred_ret;

      for (int i = 0; i < stmts.size; i++) {
        var stmt = stmts.get(i);
        bool is_last = is_tail_block && (i == stmts.size - 1);

        if (stmt is Ir.ReturnStmt) {
          var ret = (Ir.ReturnStmt) stmt;

          if (ret.value != null) {
            ret.value.cast_to = null;
            if (target_ret.kind != TypeKind.VOID && target_ret.kind != TypeKind.UNKNOWN &&
                needs_cast(ret.value.inferred_type, target_ret)) {
              ret.value.cast_to = target_ret;
            }
          }
          else if (target_ret.kind != TypeKind.VOID && target_ret.kind != TypeKind.UNKNOWN) {
            var nil_lit = new Ir.LiteralExpr(new RbType(TypeKind.NIL), "null");

            if (target_ret.kind == TypeKind.DYNAMIC) {
              nil_lit.cast_to = RbType.dyn();
            }
            ret.value = nil_lit;
          }
        }
        else if (stmt is Ir.IfStmt) {
          var ifs = (Ir.IfStmt) stmt;
          sync_lambda_block_returns(ifs.then_block, inferred_ret, expected_ret, is_last);

          if (ifs.else_block != null) {
            sync_lambda_block_returns(ifs.else_block, inferred_ret, expected_ret, is_last);
          }
        }
        else if (stmt is Ir.CaseStmt) {
          var cs = (Ir.CaseStmt) stmt;

          foreach (var br in cs.branches) {
            sync_lambda_block_returns(br.body, inferred_ret, expected_ret, is_last);
          }

          if (cs.else_block != null) {
            sync_lambda_block_returns(cs.else_block, inferred_ret, expected_ret, is_last);
          }
        }
        else if (stmt is Ir.NextStmt) {
          var nxt = (Ir.NextStmt) stmt;
          if (nxt.value != null) {
            nxt.value.cast_to = null;
            if (target_ret.kind != TypeKind.VOID && target_ret.kind != TypeKind.UNKNOWN) {
              propagate_expected_type(nxt.value, target_ret);
              if (needs_cast(nxt.value.inferred_type, target_ret)) {
                nxt.value.cast_to = target_ret;
              }
            }
          }
        }
        else if (is_last && stmt is Ir.ExprStmt) {
          var estmt = (Ir.ExprStmt) stmt;
          estmt.expr.cast_to = null;
          bool is_void_target = (expected_ret != null && expected_ret.kind == TypeKind.VOID);
          bool has_explicit_target = (expected_ret != null && expected_ret.kind != TypeKind.VOID && expected_ret.kind != TypeKind.UNKNOWN);
          bool should_return = (!is_void_target &&
                                (has_explicit_target ||
                                 (inferred_ret.kind != TypeKind.VOID &&
                                  inferred_ret.kind != TypeKind.UNKNOWN &&
                                  inferred_ret.kind != TypeKind.NIL)) &&
                                estmt.expr.inferred_type.kind != TypeKind.VOID);
          estmt.is_implicit_return = should_return;

          if (should_return && target_ret.kind != TypeKind.VOID && target_ret.kind != TypeKind.UNKNOWN &&
              needs_cast(estmt.expr.inferred_type, target_ret)) {
            estmt.expr.cast_to = target_ret;
          }
        }


      }
    }


    internal static bool is_c_scalar_class (RbType t) {
      if (t.kind != TypeKind.CLASS || t.class_name == null) return false;
      switch (t.class_name) {
      case "int" : case "uint"
        : case "int8" : case "uint8"
        : case "int16" : case "uint16"
        : case "int32" : case "uint32"
        : case "uint64"
        : case "long" : case "ulong"
        : case "size_t" : case "ssize_t"
        : case "char" : case "uchar"
        : return true;

      default:
        return false;
      }
    }

    private void analyze_stmt_list (Gee.List<Ir.Stmt> stmts, Scope scope, bool is_return_position) {
      for (int i = 0; i < stmts.size; i++) {
        bool is_tail = is_return_position && (i == stmts.size - 1);
        var stmt = stmts[i];

        if (stmt is Ir.RaiseStmt) {
          var rstmt = (Ir.RaiseStmt) stmt;

          if (rstmt.message_expr != null) {
            infer_expr(rstmt.message_expr, scope);
          }

          if (rescue_depth == 0 && current_method != null) {
            current_method.can_throw = true;
          }
        }
        else if (stmt is Ir.BeginRescueStmt) {
          var br = (Ir.BeginRescueStmt) stmt;

          if (br.rescues.size > 0) rescue_depth++;
          analyze_block(br.try_block, scope, is_tail);

          if (br.rescues.size > 0) rescue_depth--;

          foreach (var rc in br.rescues) {
            var rscope = new Scope(scope);

            if (rc.var_name != null) {
              rscope.define_or_unify(rc.var_name, new RbType(TypeKind.CLASS, "GLib.Error"));
            }
            analyze_block(rc.body, rscope, is_tail);
          }

          if (br.ensure_block != null) {
            analyze_block(br.ensure_block, scope, false);

            if (br.rescues.size == 0 && rescue_depth == 0 && current_method != null) {
              current_method.can_throw = true;
            }
          }

          if (is_tail) {
            var acc = br.try_block.evaluated_type;

            foreach (var rc in br.rescues) {
              acc = RbType.unify(acc, rc.body.evaluated_type);
            }
            collected_return_type = RbType.unify(collected_return_type, acc);
          }


        }
        else if (stmt is Ir.AssignStmt) {
          analyze_assign((Ir.AssignStmt) stmt, scope);
        }
        else if (stmt is Ir.IfStmt) {
          var ifs = (Ir.IfStmt) stmt;


          infer_expr(ifs.condition, scope);
          analyze_block(ifs.then_block, new Scope(scope), is_tail);

          if (ifs.else_block != null) {
            analyze_block(ifs.else_block, new Scope(scope), is_tail);
          }
        }
        else if (stmt is Ir.ForStmt) {
          var f = (Ir.ForStmt) stmt;
          var col_t = infer_expr(f.collection, scope);

          if (col_t.kind == TypeKind.HASH) {
            var entry_t = new RbType(TypeKind.CLASS, "Gee.Map.Entry");

            if (col_t.type_args.size >= 1) entry_t.type_args.add(col_t.type_args.get(0));

            if (col_t.type_args.size >= 2) entry_t.type_args.add(col_t.type_args.get(1));
            f.elem_type = entry_t;
          }
          else if (f.collection is Ir.RangeExpr || col_t.kind == TypeKind.RANGE) {
            f.elem_type = RbType.int64();
          }
          else if (col_t.type_args.size > 0) {
            var elem = col_t.type_args.get(0).copy();
            if (col_t.class_name != null && col_t.class_name.has_prefix("RubyRuntime.Generator<")) {
              elem.is_nullable = true;
            } else {
              elem.is_nullable = false;
            }
            f.elem_type = elem;
          }
          else {
            f.elem_type = RbType.dyn();
          }

          var loop_scope = new Scope(scope);
          loop_scope.define_or_unify(f.var_name, f.elem_type);
          analyze_block(f.body, loop_scope, false);
        }

        else if (stmt is Ir.WhileStmt) {
          var ws = (Ir.WhileStmt) stmt;
          infer_expr(ws.condition, scope);
          analyze_block(ws.body, new Scope(scope), false);
        }
        else if (stmt is Ir.CaseStmt) {
          var cs = (Ir.CaseStmt) stmt;

          if (cs.subject != null) infer_expr(cs.subject, scope);

          foreach (var br in cs.branches) {
            foreach (var m in br.matches) infer_expr(m, scope);
            analyze_block(br.body, new Scope(scope), is_tail);
          }

          if (cs.else_block != null) {
            analyze_block(cs.else_block, new Scope(scope), is_tail);
          }
        }
        else if (stmt is Ir.ExprStmt) {
          var estmt = (Ir.ExprStmt) stmt;
          if (estmt.expr is Ir.CallExpr && !is_tail) {
            ((Ir.CallExpr) estmt.expr).is_statement = true;
          }
          infer_expr(estmt.expr, scope);

          if (is_tail && estmt.expr.inferred_type.kind != TypeKind.VOID) {
            estmt.is_implicit_return = true;
          }
        }
         else if (stmt is Ir.ReturnStmt) {
           var ret = (Ir.ReturnStmt) stmt;

           if (ret.value != null) {
             var rt = infer_expr(ret.value, scope);
             if (current_method != null && current_method.return_type.kind != TypeKind.UNKNOWN) {
               propagate_expected_type(ret.value, current_method.return_type);
               rt = ret.value.inferred_type;
             }

             if (collected_return_type != null) {
               collected_return_type = RbType.unify(collected_return_type, rt);
             }
           }
           else if (collected_return_type != null) {
             collected_return_type = RbType.unify(collected_return_type, new RbType(TypeKind.NIL));
           }
         }

        else if (stmt is Ir.NextStmt) {
          var nxt = (Ir.NextStmt) stmt;

          if (nxt.value != null) {
            var vt = infer_expr(nxt.value, scope);

            // If inside a `.map` / `.select` block, unify `next val` into the block's evaluated_type
            if (current_block_yield_type != null) {
              propagate_expected_type(nxt.value, current_block_yield_type);
              vt = nxt.value.inferred_type;
              current_block_yield_type = RbType.unify(current_block_yield_type, vt);
            }
          }
        }
        else if (stmt is Ir.BreakStmt) {
          var brk = (Ir.BreakStmt) stmt;

          if (brk.value != null) {
            var vt = infer_expr(brk.value, scope);

            if (current_loop_break_type != null) {
              propagate_expected_type(brk.value, current_loop_break_type);
              vt = brk.value.inferred_type;
              current_loop_break_type = RbType.unify(current_loop_break_type, vt);
            }
          }
        }


      }

      // scope.finalize_nil_locals ();
    }
    
    private void analyze_assign (Ir.AssignStmt assign, Scope scope) {
      var val_type = infer_expr(assign.value, scope);
      if (assign.explicit_type != null) {
        if (assign.value is Ir.CallExpr) {
          var c = (Ir.CallExpr) assign.value;
          if (c.method_name == "call" && c.receiver != null &&
              c.receiver.inferred_type.kind == TypeKind.DELEGATE &&
              c.receiver.inferred_type.class_name != null &&
              symtab.delegates.has_key(c.receiver.inferred_type.class_name)) {
            var del_decl = symtab.delegates[c.receiver.inferred_type.class_name];
            refine_block_delegate_from_call(del_decl, c.args, false, assign.explicit_type);
            c.inferred_type = assign.explicit_type.copy();
            val_type = c.inferred_type;
          }
        }
        else if (assign.value is Ir.YieldExpr && current_method != null && current_method.block_param_name != null) {
          var y = (Ir.YieldExpr) assign.value;
          var btype = scope.lookup_local(current_method.block_param_name);
          if (btype != null && btype.class_name != null && symtab.delegates.has_key(btype.class_name)) {
            var del_decl = symtab.delegates[btype.class_name];
            refine_block_delegate_from_call(del_decl, y.args, false, assign.explicit_type);
            y.inferred_type = assign.explicit_type.copy();
            val_type = y.inferred_type;
          }
        }
      }


      if (assign.explicit_type != null && assign.value is Ir.CallExpr) {
        var c = (Ir.CallExpr) assign.value;
        if (c.receiver is Ir.VarRefExpr && ((Ir.VarRefExpr) c.receiver).name == "JSON" &&
            c.method_name == "parse" && c.args.size == 1) {
          c.inferred_type = assign.explicit_type.copy();
          string? target_cls = null;
          if (c.inferred_type.kind == TypeKind.CLASS) {
            target_cls = c.inferred_type.class_name;
          }
          else if (c.inferred_type.kind == TypeKind.ARRAY && c.inferred_type.type_args.size > 0 &&
                   c.inferred_type.type_args.get(0).kind == TypeKind.CLASS) {
            target_cls = c.inferred_type.type_args.get(0).class_name;
          }
          if (target_cls != null) {
            var tcsym = resolve_class_symbol(target_cls);
            if (tcsym != null && !tcsym.is_interface && !tcsym.decl.is_external) {
              tcsym.decl.is_gobject = true;
              if (!tcsym.decl.interfaces.contains("Json.Serializable")) {
                tcsym.decl.interfaces.add("Json.Serializable");
              }
            }
          }
        }
      }
      
   if (assign.value is Ir.CallExpr) {
     var cnew = (Ir.CallExpr) assign.value;
     if (cnew.method_name == "new" && cnew.inferred_type.kind == TypeKind.CLASS && cnew.inferred_type.class_name != null) {
       var scsym = resolve_class_symbol(cnew.inferred_type.class_name);
       if (scsym != null && scsym.is_struct) {
         string sqname = (scsym.decl.namespace_name != null && scsym.decl.namespace_name.length > 0 && !scsym.decl.name.contains("."))
                         ? @"$(scsym.decl.namespace_name).$(scsym.decl.name)"
                         : scsym.decl.name;
         bool has_kw_arg = false;
         foreach (var a in cnew.args) {
           if (a is Ir.KeywordArgExpr) { has_kw_arg = true; break; }
         }
         if (cnew.args.size == 1 && cnew.args.get(0) is Ir.HashExpr) {
           var sinit = try_lower_struct_literal(cnew.args.get(0), new RbType(TypeKind.CLASS, sqname));
           if (sinit != null) {
             assign.value = sinit;
             val_type = sinit.inferred_type;
           }
         } else if (has_kw_arg) {
           var sinit = new Ir.StructInitExpr(sqname);
           int pos_idx = 0;
           foreach (var a in cnew.args) {
             if (a is Ir.KeywordArgExpr) {
               var kw = (Ir.KeywordArgExpr) a;
               kw.value.cast_to = null;
               RbType? target_ft = scsym.properties.has_key(kw.key)
                                   ? scsym.properties[kw.key].rb_type
                                   : (scsym.fields.has_key(kw.key) ? scsym.fields[kw.key].rb_type : null);
               if (target_ft != null && needs_cast(kw.value.inferred_type, target_ft)) {
                 kw.value.cast_to = target_ft;
               }
               sinit.field_values[kw.key] = kw.value;
             } else if (pos_idx < scsym.decl.properties.size) {
               var pd = scsym.decl.properties.get(pos_idx);
               a.cast_to = null;
               if (needs_cast(a.inferred_type, pd.rb_type)) {
                 a.cast_to = pd.rb_type;
               }
               sinit.field_values[pd.name] = a;
               pos_idx++;
             }
           }
           assign.value = sinit;
           val_type = sinit.inferred_type;
         } else if (cnew.args.size == 0) {
           bool has_default_ctor = false;
           if (scsym.methods.has_key("initialize")) {
             var init_m = scsym.methods["initialize"];
             if (init_m.params.size == 0 || init_m.params.get(0).default_value != null) {
               has_default_ctor = true;
             }
           }
           if (!has_default_ctor) {
             var sinit = new Ir.StructInitExpr(sqname);
             assign.value = sinit;
             val_type = sinit.inferred_type;
           }
         }

       }
     }
   }



      // 2048.
      RbType? existing_target_type = assign.explicit_type;
      if (existing_target_type == null && assign.target_kind == Ir.AssignTargetKind.LOCAL) {
        var prev_t = scope.lookup_local(assign.target_name);
        if (prev_t != null && prev_t.kind != TypeKind.NIL && prev_t.kind != TypeKind.UNKNOWN && prev_t.kind != TypeKind.DYNAMIC) {
          existing_target_type = prev_t;
        }
      }

         var target_type = existing_target_type ?? val_type;

         if (existing_target_type != null) {
           propagate_expected_type(assign.value, existing_target_type);
           val_type = assign.value.inferred_type;
         }

      var struct_init = try_lower_struct_literal(assign.value, target_type);
      if (struct_init != null) {
        assign.value = struct_init;
        val_type = struct_init.inferred_type;
      }
      
     var enum_init = try_coerce_enum_symbol(assign.value, target_type);
     if (enum_init != null) {
       assign.value = enum_init;
       val_type = enum_init.inferred_type;
     }



      if (assign.value is Ir.ArrayExpr && ((Ir.ArrayExpr) assign.value).elements.size == 0 &&
          target_type.kind == TypeKind.ARRAY && target_type.type_args.size > 0) {
        assign.value.inferred_type = target_type.copy();
      }
      


          if (assign.explicit_type != null && assign.explicit_type.kind == TypeKind.CLASS &&
              assign.explicit_type.class_name != null && assign.explicit_type.class_name.contains ("<") &&
              assign.value is Ir.CallExpr && ((Ir.CallExpr) assign.value).method_name == "new") {
            assign.value.inferred_type = assign.explicit_type.copy ();
          } else if (assign.explicit_type != null && needs_cast (val_type, assign.explicit_type)) {
            assign.value.cast_to = assign.explicit_type;
          }

      switch (assign.target_kind) {
      case Ir.AssignTargetKind.LOCAL:
        assign.is_first_declaration = !scope.has_local(assign.target_name);

        if (assign.is_first_declaration) {
          scope.record_first_decl(assign.target_name, assign);
        }

        if (assign.explicit_type != null) {
          scope.define_explicit(assign.target_name, target_type);
        }
        else {
          scope.define_or_unify(assign.target_name, target_type);
        }

        var bound = scope.lookup_local(assign.target_name);
        if (bound != null) {
          if (assign.value is Ir.ArrayExpr || assign.value is Ir.HashExpr) {
            assign.value.inferred_type = bound;
          }
          if (bound.kind == TypeKind.DYNAMIC && assign.value.cast_to == null && needs_cast(val_type, bound)) {
            assign.value.cast_to = bound;
          }
        }
        break;



       case Ir.AssignTargetKind.IVAR:
         var target_csym = current_class ?? (symtab.classes.has_key("R2VMain") ? symtab.classes["R2VMain"] : null);
         if (target_csym != null && assign.value is Ir.ArrayExpr &&
             ((Ir.ArrayExpr) assign.value).elements.size == 0) {
           var vala_field_name = "_" + assign.target_name.replace("@", "");

           foreach (var f in target_csym.fields.values) {
             if ((f.name == vala_field_name || f.name == assign.target_name) &&
                 f.rb_type.kind == TypeKind.ARRAY && f.rb_type.type_args.size > 0) {
               assign.value.inferred_type = f.rb_type.copy();
               target_type = f.rb_type.copy();
               break;
             }
           }
         }
         assign_class_ivar(assign.target_name, target_type, false);
         break;

      case Ir.AssignTargetKind.CVAR:
        assign_class_ivar(assign.target_name, target_type, true);
        break;
      }
    }

    private void assign_class_ivar (string ruby_name, RbType target_type, bool is_static) {
      var owner_cls = current_class ?? (symtab.classes.has_key("R2VMain") ? symtab.classes["R2VMain"] : null);
      if (owner_cls == null) return;
      var vala_name = is_static ? ruby_name.replace("@@", "_s_") : ruby_name.replace("@", "_");

      // 1. Check self & ancestors for an existing FieldDecl
      string? cur = owner_cls.decl.name;
      while (cur != null && symtab.classes.has_key(cur)) {
        var csym = symtab.classes[cur];

        if (csym.fields.has_key(vala_name)) {
          csym.fields[vala_name].rb_type = RbType.unify(csym.fields[vala_name].rb_type, target_type);
          return;
        }
        cur = csym.decl.super_class;
      }

      // 2. If not on an ancestor, record on owner_cls (and unify with matching attr_* property if present)
      owner_cls.record_ivar(ruby_name, target_type, is_static);

      if (!is_static) {
        var raw = ruby_name.substring(1);
        var prop = resolve_property(owner_cls.decl.name, raw);

        if (prop != null) {
          var unified = RbType.unify(prop.rb_type, target_type);
          prop.rb_type = unified;

          if (owner_cls.fields.has_key(vala_name)) {
            owner_cls.fields[vala_name].rb_type = unified;
          }
        }
      }
    }


    internal RbType? resolve_field_type (string start_class, string field_name) {
      string? cur = start_class;
      while (cur != null && symtab.classes.has_key(cur)) {
        var csym = symtab.classes[cur];

        if (csym.fields.has_key(field_name)) {
          return csym.fields[field_name].rb_type;
        }
        cur = csym.decl.super_class;
      }
      return null;
    }

    private RbType infer_call (Ir.CallExpr call, Scope scope) {
      last_scope = scope;
      foreach (var arg in call.args) {
        infer_expr(arg, scope);
      }


      RbType? recv_type = call.receiver != null ? infer_expr (call.receiver, scope) : null;

      var ictx = CallInferContext() {
        call = call,
        recv_type = recv_type,
        scope = scope,
        analyzer = this
      };


      /* if (recv_type != null && recv_type.kind == TypeKind.CLASS && recv_type.class_name == "Gee.Map.Entry" && call.args.size == 0) {
         //... moved into HashCallInferer
       */

      CoreCallInferer.singleton.analyze_block(ref ictx);

      

      foreach (var ci in CallInferer.inferers) {
        ci.infer(ref ictx);

        if (ictx.is_stopped && ictx.inferred != null) {
          call.inferred_type = ictx.inferred;
          return ictx.inferred;
        }
      }

      if (!ictx.is_stopped) {
        CoreCallInferer.singleton.analyze_block(ref ictx);
        if (ictx.is_stopped && ictx.inferred != null) {
          call.inferred_type = ictx.inferred;
          return ictx.inferred;
        }
      }




      // *CollectionsCallInferer*
      // 5. Collection operators & iterators on ArrayList<T> and T[]


      // *PropertiesCallInferer*
      // 6. properties

      // *ClassAsReceiverCallInferer*
      // 7. Constructor call: ClassName.new(...)


      // *ClassAsReceiverCallInferer*
      // 8. Constructor call: ClassName.new(...)

      // 9. User-defined instance or global method call
      call.inferred_type = RbType.unknown();
      return call.inferred_type;
    }

    private Ir.MethodDecl? find_static_in_hierarchy(ClassSymbol ? start, string name, Gee.HashSet<string>? visited = null) {
      if (start == null) return null;
      var seen = visited ?? new Gee.HashSet<string> ();

      if (seen.contains(start.decl.name))  return null;
      seen.add(start.decl.name);

      if (start.static_methods.has_key(name))  return start.static_methods[name];

      if (start.decl.super_class != null && symtab.classes.has_key(start.decl.super_class)) {
        return find_static_in_hierarchy(symtab.classes[start.decl.super_class], name, seen);
      }
      return null;
    }

    private Scope? last_scope = null;
    public bool do_resolved (
      out RbType? rt,
      ClassSymbol? csym,
      Ir.CallExpr call,
      Ir.MethodDecl? rm = null,
      bool mark_call_resolved = true,
      string? exname = null,
      RbType? infered_type = null,
      bool is_static_call = false
      ) {
      Ir.MethodDecl? target = rm;
      var name = exname ?? call.sane_method_name;

      if (target == null && csym != null) {
        if (is_static_call) {
          target = find_static_in_hierarchy(csym, name);

          // Static getter fallback: `WebContext.default` -> `WebContext.get_default()`
          if (target == null && call.args.size == 0 && call.iterator_block == null &&
              !name.has_prefix("get_") && !call.method_name.has_suffix("=") &&
              !call.method_name.has_suffix("?") && !call.method_name.has_suffix("!")) {
            var get_name = @"get_$name";
            var get_m = find_static_in_hierarchy(csym, get_name);
            if (get_m != null && get_m.params.size == 0) {
              target = get_m;
              call.method_name = get_name;
              call.is_property_access = false;
            }
          }

          // Static setter fallback: `WebContext.default = v` -> `WebContext.set_default(v)`
          if (target == null && call.method_name.has_suffix("=") && call.args.size == 1 &&
              call.method_name != "==" && call.method_name != "!=" &&
              call.method_name != "<=" && call.method_name != ">=") {
            var base_name = call.method_name.substring(0, call.method_name.length - 1);
            var set_name = @"set_$base_name";
            var set_m = find_static_in_hierarchy(csym, set_name);
            if (set_m != null && set_m.params.size == 1) {
              target = set_m;
              call.method_name = set_name;
              call.is_property_access = false;
            }
          }
        }


        if (target == null && csym.methods.has_key(name)) {
          target = csym.methods[name];
        }

        if (target == null && !is_static_call) {
          target = find_in_hierarchy(csym, name, false);
        }
      }
      
      if (target != null || name == "new") {
        if (target != null) {
          last_resolved_method = target;
          if (mark_call_resolved && name != "new") call.resolved_method = target;

          if (target.can_throw) {
            call.can_throw = true;

            if (rescue_depth == 0 && current_method != null) {
              current_method.can_throw = true;
            }
          }

                    propagate_call_args(call, target);

          if (target.generic_params.size > 0) {
            var bindings = new Gee.HashMap<string, RbType> ();
            int pos_i = 0;
            for (int pi = 0; pi < target.params.size; pi++) {
              var p = target.params[pi];
              if (p.is_keyword || p.is_keyword_rest || p.name == target.block_param_name) continue;
              if (p.is_rest) {
                RbType? et = p.rb_type.element_type;
                if (et == null && p.rb_type.type_args.size > 0) {
                  et = p.rb_type.type_args.get(0);
                }
                if (et != null && et.kind == TypeKind.CLASS && et.class_name != null && target.generic_params.contains(et.class_name)) {
                  var unified = RbType.unknown();
                  for (int ai = pos_i; ai < call.args.size; ai++) {
                    var a = call.args[ai];
                    if (a is Ir.KeywordArgExpr || a is Ir.AssocSplatExpr || a is Ir.LambdaExpr) continue;
                    RbType at = a.inferred_type;
                    if (a is Ir.SplatExpr) {
                      var sp_t = ((Ir.SplatExpr) a).expr.inferred_type;
                      if (sp_t.element_type != null) {
                        at = sp_t.element_type;
                      } else if (sp_t.type_args.size > 0) {
                        at = sp_t.type_args.get(0);
                      } else {
                        at = RbType.dyn();
                      }
                    }
                    unified = RbType.unify(unified, at);
                  }
                  if (unified.kind != TypeKind.UNKNOWN) {
                    bindings[et.class_name] = unified;
                  }
                }
                break;
              } else if (pos_i < call.args.size) {
                var a = call.args[pos_i++];
                if (p.rb_type.kind == TypeKind.CLASS && p.rb_type.class_name != null && target.generic_params.contains(p.rb_type.class_name)) {
                  if (a.inferred_type.kind != TypeKind.UNKNOWN) {
                    if (bindings.has_key(p.rb_type.class_name)) {
                      bindings[p.rb_type.class_name] = RbType.unify(bindings[p.rb_type.class_name], a.inferred_type);
                    } else {
                      bindings[p.rb_type.class_name] = a.inferred_type.copy();
                    }
                  }
                }
              }
            }

            call.call_type_args.clear();
            foreach (var gp in target.generic_params) {
              RbType bound = bindings.has_key(gp) ? bindings[gp] : RbType.dyn();
              call.call_type_args.add(bound.to_generic_arg());
            }
          }
        }

        RbType base_ret;
        if (infered_type != null) {
          base_ret = infered_type;
        } else if (target != null) {
          base_ret = target.return_type.copy();
        } else if (name == "new" && csym != null) {
          base_ret = new RbType(TypeKind.CLASS, csym.full_name.replace("::", "."));
        } else {
          base_ret = RbType.unknown();
        }

        if (target != null && target.generic_params.size > 0 && call.call_type_args.size == target.generic_params.size) {
          if (base_ret.kind == TypeKind.CLASS && base_ret.class_name != null) {
            string cname = base_ret.class_name;
            for (int gi = 0; gi < target.generic_params.size; gi++) {
              var gp = target.generic_params[gi];
              var garg = call.call_type_args[gi];
              if (cname == gp) {
                base_ret = Ruby2Vala.Parser.YardMeta.parse_type(garg);
                break;
              }
              cname = cname.replace(@"<$gp>", @"<$garg>")
                           .replace(@"<$gp,", @"<$garg,")
                           .replace(@", $gp>", @", $garg>")
                           .replace(@", $gp,", @", $garg,");
            }
            base_ret.class_name = cname;
          }
        }

        call.inferred_type = base_ret;
        rt = call.inferred_type;
        return true;
      }

      rt = null;
      return false;
    }


    public RbType infer_expr(Ir.Expr expr, Scope scope) {
      /*if (expr is Ir.ForStmt) {
        var f = (Ir.ForStmt) expr;
        var col_t = infer_expr(f.collection, scope);

        if (f.collection is Ir.RangeExpr || col_t.kind == TypeKind.RANGE) {
          stderr.printf(@"if: Range-y -  $(col_t.class_name)\n");
          f.elem_type = RbType.int64();
        }
        else if (col_t.type_args.size > 0) {
          stderr.printf(@"else if: match generator -  $(col_t.class_name)\n");
          f.elem_type = (col_t.class_name != null && col_t.class_name.has_prefix("RubyRuntime.Generator<"))
                        ? col_t.type_args.get(0).as_nullable()
                        : col_t.type_args.get(0);
        }
        else {
          stderr.printf(@"else: $(col_t.class_name)\n");
          f.elem_type = RbType.dyn();
        }

        var loop_scope = new Scope(scope);
        loop_scope.define_or_unify(f.var_name, f.elem_type);
        analyze_block(f.body, loop_scope, false);
        return new RbType(TypeKind.VOID);
      }*/

      if (expr is Ir.KeywordArgExpr) {
        var kw = (Ir.KeywordArgExpr) expr;
        kw.inferred_type = infer_expr(kw.value, scope);
        return kw.inferred_type;
      }

      if (expr is Ir.AssocSplatExpr) {
        var asp = (Ir.AssocSplatExpr) expr;

        if (asp.expr != null) {
          var inner_t = infer_expr(asp.expr, scope);

          if (inner_t.kind == TypeKind.HASH) {
            asp.inferred_type = inner_t;
          }
          else {
            asp.inferred_type = RbType.hash_of(RbType.string(), RbType.dyn());
          }
        }
        else {
          asp.inferred_type = RbType.hash_of(RbType.string(), RbType.dyn());
        }
        return asp.inferred_type;
      }


      if (expr is Ir.SplatExpr) {
        var sp = (Ir.SplatExpr) expr;

        if (sp.expr != null) {
          var inner_t = infer_expr(sp.expr, scope);

          if (inner_t.kind == TypeKind.ARRAY && inner_t.element_type != null) {
            sp.inferred_type = inner_t;
          }
          else {
            sp.inferred_type = RbType.array_of(inner_t.kind == TypeKind.UNKNOWN ? RbType.dyn() : inner_t);
          }
        }
        else {
          sp.inferred_type = RbType.array_of(RbType.dyn());
        }
        return sp.inferred_type;
      }


      foreach (var f in LanguageFeature.features) {
        var ret = f.infer_expr(this, expr, scope);

        if (ret!=null) return ret;
      }


      if (expr is Ir.LiteralExpr) {
        return expr.inferred_type;
      }

      // core $ global handling
      if (expr is Ir.GlobalRefExpr) {
        var g = (Ir.GlobalRefExpr) expr;

        var st = RbType.string();
        st.is_nullable = true;
        g.inferred_type = st;
        return st;
      }


      if (expr is Ir.MethodRefExpr) {
        var mref = (Ir.MethodRefExpr) expr;
        RbType? recv_t = null;

        if (mref.receiver != null) {
          recv_t = infer_expr(mref.receiver, scope);

          // Handle ClassName.method(:foo) where receiver is a class/namespace symbol
          if (mref.receiver is Ir.VarRefExpr) {
            var cname = ((Ir.VarRefExpr) mref.receiver).name;

            if (symtab.classes.has_key(cname) && symtab.classes[cname].methods.has_key(mref.method_name)) {
              mref.resolved_method = symtab.classes[cname].methods[mref.method_name];
            }
          }
        } else if (current_class != null) {
          var full_cls = (current_class.decl.namespace_name != null && current_class.decl.namespace_name.length > 0)
                         ? @"$(current_class.decl.namespace_name).$(current_class.decl.name)"
                         : current_class.decl.name;
          recv_t = new RbType(TypeKind.CLASS, full_cls);
        }

        if (mref.resolved_method == null) {
          mref.resolved_method = resolve_method(recv_t, mref.method_name);
        }

        // Also check GObject signals on the receiver class hierarchy if not in methods
        if (mref.resolved_method == null && recv_t != null && recv_t.class_name != null) {
          string? cur = recv_t.class_name;
          while (cur != null) {
            if (!symtab.classes.has_key(cur) && current_class != null &&
                current_class.decl.namespace_name != null && current_class.decl.namespace_name.length > 0) {
              var qualified = @"$(current_class.decl.namespace_name).$cur";
              if (symtab.classes.has_key(qualified)) cur = qualified;
            }
            if (!symtab.classes.has_key(cur)) break;

            var csym = symtab.classes[cur];
            if (csym.signals.has_key(mref.method_name)) {
              mref.resolved_method = csym.signals[mref.method_name];
              break;
            }
            cur = csym.decl.super_class;
          }
        }

        if (mref.resolved_method != null && !mref.resolved_method.is_signal) {
          var target_m = mref.resolved_method;
          var ptypes = new Gee.ArrayList<RbType> ();
          foreach (var p in target_m.params) {
            ptypes.add(qualify_rb_type(p.rb_type));
          }
          var ret_t = qualify_rb_type(target_m.return_type.kind != TypeKind.UNKNOWN
                                      ? target_m.return_type
                                      : new RbType(TypeKind.VOID));
          var del_name = canonical_block_delegate_name(ptypes, ret_t);

          if (!symtab.delegates.has_key(del_name) && current_program != null) {
            var del_decl = new Ir.MethodDecl();
            del_decl.name = del_name;
            del_decl.is_delegate = true;
            del_decl.delegate_type_name = del_name;
            del_decl.return_explicit = true;
            del_decl.return_type = ret_t;
            del_decl.can_throw = target_m.can_throw;

            for (int i = 0; i < ptypes.size; i++) {
              var dp = new Ir.ParamDecl();
              dp.name = @"a$i";
              dp.rb_type = ptypes.get(i);
              dp.is_explicit = true;
              del_decl.params.add(dp);
            }

            symtab.delegates[del_name] = del_decl;
            current_program.top_level_methods.add(del_decl);
          }

          mref.inferred_type = new RbType(TypeKind.DELEGATE, del_name);
          return mref.inferred_type;
        }

        mref.inferred_type = new RbType(TypeKind.DELEGATE, mref.method_name);
        return mref.inferred_type;
      }



 if (expr is Ir.TernaryExpr) {
   var tern = (Ir.TernaryExpr) expr;
   infer_expr(tern.cond, scope);
   var tt = infer_expr(tern.true_expr, scope);
   var ft = infer_expr(tern.false_expr, scope);
   propagate_expected_type(tern.false_expr, tt);
   propagate_expected_type(tern.true_expr, ft);
   tern.inferred_type = RbType.unify(tern.true_expr.inferred_type, tern.false_expr.inferred_type);
   if (tern.inferred_type.is_nullable &&
       (tern.inferred_type.kind == TypeKind.INT ||
        tern.inferred_type.kind == TypeKind.FLOAT ||
        tern.inferred_type.kind == TypeKind.BOOL)) {
     if (tern.true_expr.inferred_type.kind != TypeKind.NIL && !tern.true_expr.inferred_type.is_nullable) {
       tern.true_expr.cast_to = tern.inferred_type.copy();
     }
     if (tern.false_expr.inferred_type.kind != TypeKind.NIL && !tern.false_expr.inferred_type.is_nullable) {
       tern.false_expr.cast_to = tern.inferred_type.copy();
     }
   }
   return tern.inferred_type;
 }



      if (expr is Ir.LambdaExpr) {
        var lam = (Ir.LambdaExpr) expr;
        lam.captured_scope = scope;
        analyze_lambda_body(lam, scope);

        if (lam.inferred_type.kind == TypeKind.UNKNOWN) {
          lam.inferred_type = new RbType(TypeKind.DELEGATE, "Lambda");
        }
        return lam.inferred_type;
      }



      if (expr is Ir.YieldExpr) {
        var y = (Ir.YieldExpr) expr;

        if (rescue_depth == 0 && current_method != null) {
          current_method.can_throw = true;
        }


        foreach (var arg in y.args) {
          infer_expr(arg, scope);
        }

        if (current_method != null && current_method.block_param_name != null) {
          var btype = scope.lookup_local(current_method.block_param_name);

          if (btype != null && btype.class_name != null && symtab.delegates.has_key(btype.class_name)) {
            var del_decl = symtab.delegates[btype.class_name];
            bool is_stmt_yield = false; // or pass `is_statement` on `Ir.YieldExpr` from `ExprStmt`!
            refine_block_delegate_from_call(del_decl, y.args, is_stmt_yield);

            propagate_call_args_list(y.args, del_decl);
            y.inferred_type = del_decl.return_type;
            return y.inferred_type;
          }
        }
        y.inferred_type = RbType.dyn();
        return y.inferred_type;
      }

     if (expr is Ir.VarRefExpr) {
       var vref = (Ir.VarRefExpr) expr;
       var owner_cls = current_class ?? (symtab.classes.has_key("R2VMain") ? symtab.classes["R2VMain"] : null);

       if (vref.name == "$?") {
         vref.inferred_type = RbType.int64();
         return vref.inferred_type;
       }



       if (vref.name == "self" && owner_cls != null) {
         vref.inferred_type = new RbType(TypeKind.CLASS, owner_cls.decl.name);
         return vref.inferred_type;
       }
       
       

             if (vref.kind == Ir.AssignTargetKind.LOCAL) {
         vref.inferred_type = scope.lookup_local(vref.name) ?? RbType.unknown();

         if (vref.name == "ARGV") vref.inferred_type = RbType.vala_array_of(RbType.string());

         if (vref.name == "_rb_progname") vref.inferred_type = RbType.string();

         if (vref.inferred_type.kind == TypeKind.UNKNOWN) {
           int dot = vref.name.last_index_of(".");
           if (dot > 0) {
             var cls_part = vref.name.substring(0, dot);
             var const_part = vref.name.substring(dot + 1);
             var target_csym = resolve_class_symbol(cls_part);
             if (target_csym != null) {
               if (target_csym.is_enum) {
                 vref.inferred_type = new RbType(TypeKind.CLASS, target_csym.full_name.replace("::", "."));
               } else {
                 foreach (var c in target_csym.decl.constants) {
                   if (c.name == const_part && c.value != null && c.value.inferred_type.kind != TypeKind.UNKNOWN) {
                     vref.inferred_type = c.value.inferred_type.copy();
                     break;
                   }
                 }
               }
             }
           } else if (owner_cls != null) {
             foreach (var c in owner_cls.decl.constants) {
               if (c.name == vref.name) {
                 vref.inferred_type = owner_cls.is_enum
                   ? new RbType(TypeKind.CLASS, owner_cls.full_name.replace("::", "."))
                   : (c.value != null ? c.value.inferred_type.copy() : RbType.unknown());
                 break;
               }
             }
           }
         }
       }
       else if (owner_cls != null) {
         var fname = vref.name.replace("@@", "_s_").replace("@", "_");
         var ftype = resolve_field_type(owner_cls.decl.name, fname);

         if (ftype == null && vref.kind == Ir.AssignTargetKind.IVAR) {
           var prop = resolve_property(owner_cls.decl.name, vref.name.substring(1));

           if (prop != null) ftype = prop.rb_type;
         }
         vref.inferred_type = ftype ?? RbType.unknown();
       }


     return vref.inferred_type;
   }


      if (expr is Ir.NotExpr) {
        var ne = (Ir.NotExpr) expr;
        infer_expr(ne.inner, scope);
        ne.inferred_type = RbType.bool();
        return ne.inferred_type;
      }

      if (expr is Ir.InterpolatedStringExpr) {
        var interp = (Ir.InterpolatedStringExpr) expr;

        foreach (var p in interp.parts) infer_expr(p, scope);
        interp.inferred_type = RbType.string();
        return interp.inferred_type;
      }


      if (expr is Ir.ArrayExpr) {
        var arr = (Ir.ArrayExpr) expr;
        // var elem_t = RbType.unknown ();
        // Inside `if (expr is Ir.ArrayExpr)`:
        RbType elem_t = RbType.unknown();

        foreach (var el in arr.elements) {
          var et = infer_expr(el, scope);

          if (el is Ir.SplatExpr && et.kind == TypeKind.ARRAY && et.element_type != null) {
            elem_t = RbType.unify(elem_t, et.element_type);
          }
          else {
            elem_t = RbType.unify(elem_t, et);
          }

        }

        if (elem_t.kind == TypeKind.DYNAMIC) {
          foreach (var el in arr.elements) {
            if (needs_cast(el.inferred_type, elem_t)) {
              el.cast_to = elem_t;
            }
          }
        }

        //arr.inferred_type = RbType.array_of (elem_t.kind == TypeKind.UNKNOWN ? RbType.unknown () : elem_t);
        if (elem_t.kind == TypeKind.UNKNOWN) {
          pending_empty_arrays.add(arr);
        }
        arr.inferred_type = RbType.array_of(elem_t);

        return arr.inferred_type;

      }

      if (expr is Ir.HashExpr) {
        var hash = (Ir.HashExpr) expr;
        var htype = new RbType(TypeKind.HASH);

        if (hash.entries.size == 0) {
          htype.type_args.add(RbType.unknown());
          htype.type_args.add(RbType.unknown());
          hash.inferred_type = htype;
          return htype;
        }

        var k_type = RbType.unknown();
        var v_type = RbType.unknown();

        foreach (var entry in hash.entries) {
          var kt = infer_expr(entry.key, scope);
          var vt = infer_expr(entry.value, scope);
          k_type = RbType.unify(k_type, kt);
          v_type = RbType.unify(v_type, vt);
        }

        // Box/cast individual keys or values when unified type widens (e.g. int + string -> RbValue)
        foreach (var entry in hash.entries) {
          if (needs_cast(entry.key.inferred_type, k_type)) {
            entry.key.cast_to = k_type;
          }

          if (needs_cast(entry.value.inferred_type, v_type)) {
            entry.value.cast_to = v_type;
          }
        }

        htype.type_args.add(k_type);
        htype.type_args.add(v_type);
        hash.inferred_type = htype;
        return htype;
      }

    if (expr is Ir.BinaryExpr) {
         var bin = (Ir.BinaryExpr) expr;
         var lt = infer_expr(bin.left, scope);
         var rt = infer_expr(bin.right, scope);

         var enum_r = try_coerce_enum_symbol(bin.right, lt);
         if (enum_r != null) { bin.right = enum_r; rt = enum_r.inferred_type; }
         var enum_l = try_coerce_enum_symbol(bin.left, rt);
         if (enum_l != null) { bin.left = enum_l; lt = enum_l.inferred_type; }


     if (bin.op == "&&") {
       if (lt.kind == TypeKind.BOOL && rt.kind == TypeKind.BOOL) {
         bin.inferred_type = RbType.bool();
       } else if (rt.kind == TypeKind.BOOL) {
         bin.inferred_type = RbType.bool();
       } else {
         bin.inferred_type = rt.as_nullable();
         if (needs_cast(rt, bin.inferred_type)) bin.right.cast_to = bin.inferred_type;
       }
       return bin.inferred_type;
     }

     if (bin.op == "||") {
       bin.left.cast_to = null;
       bin.right.cast_to = null;
       if (lt.kind == TypeKind.BOOL && rt.kind == TypeKind.BOOL) {

         bin.inferred_type = RbType.bool();
       } else {
         var unified = RbType.unify(lt, rt);
         if (!rt.is_nullable && rt.kind != TypeKind.NIL) {
           unified.is_nullable = false;
         }
         bin.inferred_type = unified;
         if (needs_cast(lt, bin.inferred_type)) bin.left.cast_to = bin.inferred_type;
         if (needs_cast(rt, bin.inferred_type)) bin.right.cast_to = bin.inferred_type;
       }
       return bin.inferred_type;
     }

     
        if (bin.op == "*" && lt.kind == TypeKind.STRING) {
          bin.inferred_type = RbType.string();
          return bin.inferred_type;
        }

     
        // Numeric promotion when one operand is Float/double (`GLib.TimeSpan / 1000000.0` -> `Float`)
        if (bin.op == "+" || bin.op == "-" || bin.op == "*" || bin.op == "/") {
          bool l_float = (lt.kind == TypeKind.FLOAT || (lt.kind == TypeKind.CLASS && (lt.class_name == "double" || lt.class_name == "float")));
          bool r_float = (rt.kind == TypeKind.FLOAT || (rt.kind == TypeKind.CLASS && (rt.class_name == "double" || rt.class_name == "float")));
          if (l_float || r_float) {
            bin.inferred_type = new RbType(TypeKind.FLOAT);
            return bin.inferred_type;
          }
        }

        if (bin.op == "%" && lt.kind == TypeKind.STRING) {
          bin.inferred_type = RbType.string();
          return bin.inferred_type;
        }
        
        // Bitwise flags operations (`|`, `&`, `^`) on Vala enums
        if (lt.kind == TypeKind.CLASS && lt.class_name != null &&
            (bin.op == "|" || bin.op == "&" || bin.op == "^")) {
          var lsym = resolve_class_symbol(lt.class_name);
          if (lsym != null && (lsym.is_enum || lsym.decl.is_enum)) {
            bin.inferred_type = lt.copy();
            return bin.inferred_type;
          }
        }



        // Class operator overloading (`+`, `-`, `*`, `/`, `%`, `<<`, `>>`, `<`, `<=`, `>`, `>=`, `<=>`)
        // Class operator overloading (`+`, `-`, `*`, `/`, `%`, `<<`, `>>`, `<`, `<=`, `>`, `>=`, `<=>`)
        if (lt.kind == TypeKind.CLASS && lt.class_name != null &&
            lt.class_name != "int64" && lt.class_name != "double" &&
            !is_c_scalar_class(lt)) {
          var op_fn = operator_method_name(bin.op);

          //var op_m = (op_fn != null) ? resolve_method(lt, op_fn) : null;
          var op_m = (op_fn != null) ? resolve_operator_method(lt, op_fn, rt) : null;
          if (op_m != null && op_m.params.size >= 1) {
            bin.resolved_method = op_m;
            var p0 = op_m.params.get(0).rb_type;
            if (needs_cast(rt, p0)) {
              bin.right.cast_to = p0;
            }
            bin.inferred_type = op_m.return_type;
            return bin.inferred_type;
          }



          // Derive `<`, `<=`, `>`, `>=`, `==`, `!=` from `<=>` (`_op_cmp`) or Vala `compare(...)`
          if (bin.op == "<" || bin.op == "<=" || bin.op == ">" || bin.op == ">=" ||
              ((bin.op == "==" || bin.op == "!=") && rt.kind != TypeKind.NIL)) {
            var cmp_m = resolve_method(lt, "_op_cmp") ?? resolve_method(lt, "compare");
            if (cmp_m != null && cmp_m.params.size == 1) {
              bin.resolved_method = cmp_m;
              var p0 = cmp_m.params.get(0).rb_type;
              if (needs_cast(rt, p0)) {
                bin.right.cast_to = p0;
              }
              bin.inferred_type = RbType.bool();
              return bin.inferred_type;
            }
          }
        }
        
        if (bin.op == "<=>") {
          bin.inferred_type = RbType.int64();
          return bin.inferred_type;
        }





        if (bin.op == "==" || bin.op == "!=" || bin.op == "<" ||
            bin.op == ">" || bin.op == "<=" || bin.op == ">=" || bin.op == "=~" || bin.op == "!~") {
          bin.inferred_type = RbType.bool();
        }
        else {
          bin.inferred_type = RbType.unify(lt, rt);
        }
        return bin.inferred_type;
      }


      if (expr is Ir.ArrayExpr) {
        var arr = (Ir.ArrayExpr) expr;
        var elem_t = RbType.unknown();

        foreach (var el in arr.elements) {
          elem_t = RbType.unify(elem_t, infer_expr(el, scope));
        }

        if (elem_t.kind == TypeKind.UNKNOWN) elem_t = RbType.dyn();
        arr.inferred_type = RbType.array_of(elem_t);
        return arr.inferred_type;
      }

      if (expr is Ir.CallExpr) {
        return infer_call((Ir.CallExpr)expr, scope);
      }

   if (expr is Ir.OrAssignExpr) {
     var oa = (Ir.OrAssignExpr) expr;
     var val_type = infer_expr(oa.value, scope);

     if (oa.target_kind == Ir.AssignTargetKind.LOCAL) {
       var existing_t = scope.lookup_local(oa.target_name);
       if (existing_t != null && (existing_t.kind == TypeKind.HASH || existing_t.kind == TypeKind.ARRAY)) {
         propagate_expected_type(oa.value, existing_t);
         val_type = oa.value.inferred_type;
       }
       scope.define_or_unify(oa.target_name, val_type);
       oa.inferred_type = scope.lookup_local(oa.target_name) ?? val_type;
     }
     else if ((current_class ?? (symtab.classes.has_key("R2VMain") ? symtab.classes["R2VMain"] : null)) != null) {
       var owner_cls = current_class ?? symtab.classes["R2VMain"];
       bool is_static = (oa.target_kind == Ir.AssignTargetKind.CVAR);
       var fname = is_static ? oa.target_name.replace("@@", "_s_") : oa.target_name.replace("@", "_");
       if (owner_cls.fields.has_key(fname)) {
         var existing_ft = owner_cls.fields[fname].rb_type;
         if (existing_ft.kind == TypeKind.HASH || existing_ft.kind == TypeKind.ARRAY) {
           propagate_expected_type(oa.value, existing_ft);
           val_type = oa.value.inferred_type;
         }
       }
       owner_cls.record_ivar(oa.target_name, val_type.as_nullable(), is_static);
       oa.inferred_type = val_type;
     }
     else {
       oa.inferred_type = val_type;
     }
     return oa.inferred_type;
   }


      if (expr is Ir.SuperExpr) {
        var sup = (Ir.SuperExpr) expr;

        // If bare `super`, populate args from enclosing method's parameters
        if (sup.is_forwarding && sup.args.size == 0 && current_method != null) {
          foreach (var p in current_method.params) {
            var vref = new Ir.VarRefExpr();
            vref.kind = Ir.AssignTargetKind.LOCAL;
            vref.name = p.name;
            vref.inferred_type = p.rb_type;
            sup.args.add(vref);
          }
        }

        foreach (var arg in sup.args) {
          infer_expr(arg, scope);
        }

        // Resolve superclass method signature if superclass is defined in Ruby
        if (current_class != null && current_class.decl.super_class != null && current_method != null) {
          var super_name = current_class.decl.super_class;

          if (symtab.classes.has_key(super_name)) {
            var super_cls = symtab.classes[super_name];

            if ((sup.named_args.size > 0) || ((sup.args.size == 0) && super_cls.decl.is_external)) sup.use_gobject_construct = true;

            if (super_cls.methods.has_key(current_method.name)) {
              var super_m = super_cls.methods[current_method.name];
              propagate_call_args_list(sup.args, super_m);
              sup.inferred_type = super_m.return_type;
              return sup.inferred_type;
            }
          }
        }

        sup.inferred_type = new RbType(TypeKind.VOID);
        return sup.inferred_type;
      }

      if (expr is Ir.InlineAssignExpr) {
        var ia = (Ir.InlineAssignExpr) expr;
        var val_type = infer_expr(ia.value, scope);
        if (ia.target_kind == Ir.AssignTargetKind.LOCAL) {
          ia.is_first_declaration = !scope.has_local(ia.target_name);
          scope.define_or_unify(ia.target_name, val_type);
          ia.inferred_type = scope.lookup_local(ia.target_name) ?? val_type;
          if (ia.inferred_type.kind == TypeKind.DYNAMIC && ia.value.cast_to == null &&
              needs_cast(val_type, ia.inferred_type)) {
            ia.value.cast_to = ia.inferred_type;
          }
        } else {
          bool is_static = (ia.target_kind == Ir.AssignTargetKind.CVAR);
          assign_class_ivar(ia.target_name, val_type, is_static);
          var owner_cls = current_class ?? (symtab.classes.has_key("R2VMain") ? symtab.classes["R2VMain"] : null);
          var fname = is_static ? ia.target_name.replace("@@", "_s_") : ia.target_name.replace("@", "_");
          ia.inferred_type = (owner_cls != null && owner_cls.fields.has_key(fname))
                             ? owner_cls.fields[fname].rb_type
                             : val_type;
        }
        return ia.inferred_type;
      }



      if (expr is Ir.CompoundAssignExpr) {
        var ca = (Ir.CompoundAssignExpr) expr;
        var val_type = infer_expr(ca.value, scope);

        if (ca.target_kind == Ir.AssignTargetKind.LOCAL) {
          scope.define_or_unify(ca.target_name, val_type);
          ca.inferred_type = scope.lookup_local(ca.target_name) ?? val_type;
        }
        else if ((current_class ?? (symtab.classes.has_key("R2VMain") ? symtab.classes["R2VMain"] : null)) != null) {
          bool is_static = (ca.target_kind == Ir.AssignTargetKind.CVAR);
          current_class.record_ivar(ca.target_name, val_type, is_static);
          var fname = is_static
                      ? ca.target_name.replace("@@", "_s_")
                      : ca.target_name.replace("@", "_");
          ca.inferred_type = current_class.fields.has_key(fname)
                             ? current_class.fields[fname].rb_type
                             : val_type;
        }
        else {
          ca.inferred_type = val_type;
        }
        return ca.inferred_type;
      }

      return expr.inferred_type;
    }

    // Propagates call-site argument types into unannotated parameters, or casts arguments if param
    // is typed
    private void propagate_call_args (Ir.CallExpr call, Ir.MethodDecl target) {
      foreach (var p in target.params) {
        if (p.is_rest) {
          rest_calls.add(call);
          break;
        }
      }
      propagate_call_args_list(call.args, target);
    }

    private Ir.MethodDecl? resolve_operator_method (RbType recv_t, string op_fn, RbType arg_t) {
      if (recv_t.kind != TypeKind.CLASS || recv_t.class_name == null) return null;
      var candidates = new Gee.ArrayList<Ir.MethodDecl> ();
      string? cur = recv_t.class_name;
      while (cur != null) {
        var csym = resolve_class_symbol(cur);
        if (csym == null) break;
        var method_list = (csym.decl.methods.size > 0) ? (Gee.Collection<Ir.MethodDecl>) csym.decl.methods : csym.methods.values; 
        foreach (var m in method_list) {
          var sane = sanitize_rb_ident(m.name);
          if (!m.is_static && !m.is_constructor && m.params.size >= 1 &&
              (sane == op_fn || sane.has_prefix(@"$(op_fn)_"))) {
            candidates.add(m);
          }
        }

        cur = csym.decl.super_class;
      }
      if (candidates.size == 0) return null;
      if (candidates.size == 1) return candidates.get(0);

      // Pass 1: exact parameter type match (comparing resolved ClassSymbols so `Time` == `Ruby.Time`)
      foreach (var m in candidates) {
        var p0 = m.params.get(0).rb_type;
        if (p0.kind == arg_t.kind) {
          if (p0.kind != TypeKind.CLASS) return m;
          if (p0.class_name != null && arg_t.class_name != null &&
              p0.class_name.replace("::", ".") == arg_t.class_name.replace("::", ".")) {
            return m;
          }
          var p_csym = (p0.class_name != null) ? resolve_class_symbol(p0.class_name) : null;
          var a_csym = (arg_t.class_name != null) ? resolve_class_symbol(arg_t.class_name) : null;
          if (p_csym != null && a_csym != null && p_csym.full_name == a_csym.full_name) return m;
        }
      }


      // Pass 2: numeric widening (`Integer` -> `Float`)
      foreach (var m in candidates) {
        var p0 = m.params.get(0).rb_type;
        if ((p0.kind == TypeKind.FLOAT || p0.kind == TypeKind.INT) &&
            (arg_t.kind == TypeKind.INT || arg_t.kind == TypeKind.FLOAT || is_c_scalar_class(arg_t))) {
          return m;
        }
      }
      
      return candidates.get(0);
    }


    internal Ir.Expr? try_coerce_enum_symbol (Ir.Expr expr, RbType? expected_t) {
      if (expected_t == null || expected_t.kind != TypeKind.CLASS || expected_t.class_name == null) {
        return null;
      }
      if (!(expr is Ir.LiteralExpr)) return null;
      var lit = (Ir.LiteralExpr) expr;
      if (!lit.is_symbol) return null;

      var csym = resolve_class_symbol(expected_t.class_name);
      if (csym == null || !csym.is_enum) return null;

      var raw = lit.raw_value;
      if (raw.length >= 2 && raw.has_prefix("\"") && raw.has_suffix("\"")) {
        raw = raw.substring(1, raw.length - 2);
      }
      var member = raw.up().replace("-", "_");

      if (!csym.fields.has_key(member)) return null;

      var enum_ref = new Ir.LiteralExpr(expected_t.copy(), @"$(csym.decl.name).$member");
      return enum_ref;
    }

    internal RbType qualify_rb_type (RbType t) {
      if (t.kind == TypeKind.CLASS && t.class_name != null && !t.class_name.contains(".")) {
        var csym = resolve_class_symbol(t.class_name);
        if (csym != null && csym.decl.namespace_name != null && csym.decl.namespace_name.length > 0) {
          var copy = t.copy();
          copy.class_name = csym.decl.name.contains(".")
                            ? csym.decl.name
                            : @"$(csym.decl.namespace_name).$(csym.decl.name)";
          return copy;
        }

      }
      return t;
    }


    internal void propagate_call_args_list (Gee.List<Ir.Expr> args, Ir.MethodDecl target) {
      // Separate positional args from keyword/assoc-splat args
      var pos_args = new Gee.ArrayList<Ir.Expr> ();
      var kw_args = new Gee.ArrayList<Ir.Expr> ();

      foreach (var a in args) {
        if (a is Ir.KeywordArgExpr || a is Ir.AssocSplatExpr) {
          kw_args.add(a);
        }
        else {
          pos_args.add(a);
        }
      }

      // Locate positional boundary (`rest_idx` or first `is_keyword` / `is_keyword_rest`)
      int rest_idx = -1;
      int first_kw_param_idx = target.params.size;

      for (int j = 0; j < target.params.size; j++) {
        if (target.params[j].is_rest && rest_idx == -1) {
          rest_idx = j;
        }

        if ((target.params[j].is_keyword || target.params[j].is_keyword_rest) && first_kw_param_idx == target.params.size) {
          first_kw_param_idx = j;
        }
      }
      
      //stderr.printf("PROP_ARGS: m=%s pos=%d last_lam=%s blk_name=%s\n", target.name, pos_args.size, (pos_args.size > 0 && pos_args.get(pos_args.size - 1) is Ir.LambdaExpr) ? "YES" : "NO", target.block_param_name ?? "NULL");
      
      // 0. If trailing positional arg is a LambdaExpr for `&block` and preceding optional params were omitted,
      // insert their default values so the lambda lands in the `&block` parameter slot (e.g. `sio.each_line { |ln| ... }`)
      if (pos_args.size > 0 && pos_args.get(pos_args.size - 1) is Ir.LambdaExpr && target.block_param_name != null) {
        int block_idx = -1;
        for (int j = 0; j < target.params.size; j++) {
          if (target.params[j].name == target.block_param_name) {
            block_idx = j;
            break;
          }
        }
        int lam_pos_idx = pos_args.size - 1;
        if (block_idx > lam_pos_idx) {
          var lam_expr = pos_args.get(lam_pos_idx);
          int orig_lam_idx = args.index_of(lam_expr);
          for (int k = lam_pos_idx; k < block_idx; k++) {
            var opt_p = target.params.get(k);
            Ir.Expr? fill_expr = opt_p.default_value;
            if (fill_expr == null) {
              var pt = opt_p.rb_type;
              if (pt.kind == TypeKind.INT || pt.kind == TypeKind.FLOAT) {
                fill_expr = new Ir.LiteralExpr(pt.copy(), "0");
              } else if (pt.kind == TypeKind.BOOL) {
                fill_expr = new Ir.LiteralExpr(pt.copy(), "false");
              } else {
                fill_expr = new Ir.LiteralExpr(pt.is_nullable ? pt.copy() : new RbType(TypeKind.NIL), "null");
              }

            }
            pos_args.insert(k, fill_expr);
            if (orig_lam_idx >= 0) {
              args.insert(orig_lam_idx++, fill_expr);
            }
          }
        }
      }

      // 0b. For VAPI / extern functions with a delegate parameter before trailing parameters
      // (e.g. `GLib.Timeout.add(100) { ... }` or `foo(SourceFunc cb, int preceding)` called as `foo(preceding) { ... }`),
      // move the trailing LambdaExpr into the delegate parameter slot so all arguments align.
      else if (pos_args.size > 0 && pos_args.get(pos_args.size - 1) is Ir.LambdaExpr) {
        int del_idx = -1;
        for (int j = 0; j < first_kw_param_idx; j++) {
          var pt = target.params.get(j).rb_type;
          if (pt.kind == TypeKind.DELEGATE ||
              (pt.kind == TypeKind.CLASS && pt.class_name != null && resolve_delegate(pt.class_name) != null)) {
            del_idx = j;
            break;
          }
        }
        int lam_pos_idx = pos_args.size - 1;
        if (del_idx >= 0 && del_idx < lam_pos_idx) {
          var lam_expr = pos_args.remove_at(lam_pos_idx);
          pos_args.insert(del_idx, lam_expr);
          args.remove(lam_expr);
          int insert_at = int.min(del_idx, args.size);
          args.insert(insert_at, lam_expr);
        }
      }


      // 1. Fixed positional parameters
      int fixed_limit = (rest_idx != -1) ? rest_idx : first_kw_param_idx;
      int count = int.min(pos_args.size, fixed_limit);

      for (int i = 0; i < count; i++) {
        var arg = pos_args.get(i);

        if (arg is Ir.SplatExpr) continue;

        var param = target.params.get(i);
        arg.pass_direction = param.direction;
        arg.expected_param_type = param.rb_type;
        propagate_expected_type(arg, param.rb_type);

        var arg_struct_init = try_lower_struct_literal(arg, param.rb_type);
        if (arg_struct_init != null) {
          pos_args[i] = arg_struct_init;
          int orig_idx = args.index_of(arg);
          if (orig_idx >= 0) args[orig_idx] = arg_struct_init;
          continue;
        }
       // print("%d\n",arg.line);
        var enum_arg = try_coerce_enum_symbol(arg, param.rb_type);
        if (enum_arg != null) {
          pos_args[i] = enum_arg;
          int orig_idx = args.index_of(arg);
          if (orig_idx >= 0) args[orig_idx] = enum_arg;
          continue;
        }

        // Bridge single `GLib.Bytes` argument into `(string, size_t/long/int)` overload parameters
        if (arg.inferred_type.kind == TypeKind.CLASS && arg.inferred_type.class_name == "GLib.Bytes" &&
            param.rb_type.kind == TypeKind.STRING && (i + 1) < first_kw_param_idx) {
          var next_p = target.params.get(i + 1);
          var next_t = next_p.rb_type;
          bool next_is_len = (next_t.kind == TypeKind.INT ||
                              (next_t.kind == TypeKind.CLASS && next_t.class_name != null &&
                               (next_t.class_name == "size_t" || next_t.class_name == "ssize_t" ||
                                next_t.class_name == "long" || next_t.class_name == "ulong" ||
                                next_t.class_name == "int" || next_t.class_name == "uint" ||
                                next_t.class_name == "int64" || next_t.class_name == "uint64")));
          if (next_is_len) {
            var data_call = new Ir.CallExpr();
            data_call.receiver = arg;
            data_call.method_name = "get_data";
            data_call.inferred_type = RbType.vala_array_of(new RbType(TypeKind.CLASS, "uint8"));
            data_call.cast_to = RbType.string();

            var size_call = new Ir.CallExpr();
            size_call.receiver = arg;
            size_call.method_name = "get_size";
            size_call.inferred_type = new RbType(TypeKind.CLASS, "size_t");
            if (needs_cast(size_call.inferred_type, next_t)) {
              size_call.cast_to = next_t;
            }

            int orig_idx = args.index_of(arg);
            pos_args[i] = data_call;
            pos_args.insert(i + 1, size_call);
            if (orig_idx >= 0) {
              args[orig_idx] = data_call;
              args.insert(orig_idx + 1, size_call);
            }
            count = int.min(pos_args.size, fixed_limit);
            i++;
            continue;
          }
        }

        var del_decl = (arg is Ir.LambdaExpr) ? resolve_delegate(param.rb_type.class_name) : null;
        //stderr.printf("STEP1_DEL: i=%d param=%s cname=%s del=%s\n", i, param.name, param.rb_type.class_name ?? "NULL", del_decl != null ? "YES" : "NO");
        if (arg is Ir.LambdaExpr && del_decl != null) {
          var lam = (Ir.LambdaExpr) arg;
          lam.expected_param_type = param.rb_type;

          int pcount = int.min(lam.params.size, del_decl.params.size);

       for (int j = 0; j < pcount; j++) {
         var dpt = del_decl.params.get(j).rb_type;
         if (dpt.kind == TypeKind.CLASS && dpt.class_name != null && dpt.class_name.length == 1 && !symtab.classes.has_key(dpt.class_name)) {
           // Uninstantiated generic delegate type param (e.g. `G` in `EachWithIndexFunc<G>`) -> keep UNKNOWN so Vala infers lambda param type
           lam.params.get(j).rb_type = RbType.unknown();
         } else {
           lam.params.get(j).rb_type = dpt;
         }
         lam.params.get(j).direction = del_decl.params.get(j).direction;
       }


          lam.inferred_type = param.rb_type;
          if (del_decl.return_explicit && del_decl.return_type.kind != TypeKind.VOID) {
            lam.return_type = del_decl.return_type.copy();
          }
          var outer = (lam.captured_scope as Scope) ?? new Scope();
          analyze_lambda_body(lam, outer);
          if (del_decl.return_explicit && del_decl.return_type.kind != TypeKind.VOID) {
            sync_lambda_tail_return(lam);
          } else if (!del_decl.return_explicit) {
            del_decl.return_type = (del_decl.return_type.kind == TypeKind.VOID || del_decl.return_type.kind == TypeKind.DYNAMIC)
                                   ? lam.return_type.copy()
                                   : RbType.unify(del_decl.return_type, lam.return_type);
            sync_lambda_tail_return(lam);
          }


          continue;
        }




        if (param.direction == Ir.ParamDirection.OUT && arg is Ir.LiteralExpr && arg.inferred_type.kind == TypeKind.NIL) {
          continue;
        }

        if (arg.inferred_type.kind == TypeKind.UNKNOWN) continue;

        if (param.direction != Ir.ParamDirection.OUT) {
          if (param.is_explicit) {
            if (needs_cast(arg.inferred_type, param.rb_type)) {
              arg.cast_to = param.rb_type;
            }
          }
          else {
            param.rb_type = RbType.unify(param.rb_type, arg.inferred_type);

            if (needs_cast(arg.inferred_type, param.rb_type)) {
              arg.cast_to = param.rb_type;
            }
          }
        }
      }

      // Synthesize discard `out` arguments for omitted trailing `OUT` parameters
      // (e.g., `Json.gobject_to_data(user)` -> `Json.gobject_to_data(user, out _out_N)`)
      if (pos_args.size < fixed_limit) {
        for (int i = pos_args.size; i < fixed_limit; i++) {
          var param = target.params.get(i);
          if (param.direction == Ir.ParamDirection.OUT) {
            var discard = new Ir.LiteralExpr(new RbType(TypeKind.NIL), "null");

            discard.pass_direction = Ir.ParamDirection.OUT;
            discard.expected_param_type = param.rb_type;
            args.add(discard);
          }
          else {
            break;
          }
        }
      }

      // 2. Positional `*rest` parameter (stopping before any trailing params like `&block`)
      int trailing_after_rest = (rest_idx != -1) ? (first_kw_param_idx - (rest_idx + 1)) : 0;
      int rest_end = (rest_idx != -1) ? int.max(rest_idx, pos_args.size - trailing_after_rest) : pos_args.size;

      if (rest_idx != -1 && rest_end > rest_idx) {
        var rest_param = target.params[rest_idx];

        if (!rest_param.is_explicit) {
          RbType elem_t = rest_param.rb_type.element_type ?? RbType.unknown();

          if (!seen_rest_params.contains(rest_param)) {
            seen_rest_params.add(rest_param);

            if (elem_t.kind == TypeKind.DYNAMIC) {
              elem_t = RbType.unknown();
            }
          }

          for (int i = rest_idx; i < rest_end; i++) {
            var arg = pos_args[i];
            var arg_t = arg.inferred_type;

            if (arg_t == null || arg_t.kind == TypeKind.UNKNOWN) continue;

            if (arg is Ir.SplatExpr && arg_t.kind == TypeKind.ARRAY && arg_t.element_type != null) {
              elem_t = RbType.unify(elem_t, arg_t.element_type);
            }
            else {
              elem_t = RbType.unify(elem_t, arg_t);
            }
          }

          if (elem_t.kind != TypeKind.UNKNOWN) {
            rest_param.rb_type = RbType.array_of(elem_t);
          }
        }

        var target_elem_t = rest_param.rb_type.element_type ?? RbType.dyn();

        for (int i = rest_idx; i < rest_end; i++) {
          var arg = pos_args[i];

          if (!(arg is Ir.SplatExpr) && needs_cast(arg.inferred_type, target_elem_t)) {
            arg.cast_to = target_elem_t;
          }
        }
      }

           // 2b. Trailing parameters after `*rest` (such as `&block`)
      if (rest_idx != -1 && trailing_after_rest > 0) {
        for (int t = 0; t < trailing_after_rest && (rest_end + t) < pos_args.size; t++) {
          var arg = pos_args[rest_end + t];
          var param = target.params[rest_idx + 1 + t];
          var del_decl = (arg is Ir.LambdaExpr) ? resolve_delegate(param.rb_type.class_name) : null;
          if (arg is Ir.LambdaExpr && del_decl != null) {
            var lam = (Ir.LambdaExpr) arg;
            lam.expected_param_type = param.rb_type;
            int pcount = int.min(lam.params.size, del_decl.params.size);
            for (int j = 0; j < pcount; j++) {
              lam.params.get(j).rb_type = del_decl.params.get(j).rb_type;
              lam.params.get(j).direction = del_decl.params.get(j).direction;
            }
            lam.inferred_type = param.rb_type;
            var outer = (lam.captured_scope as Scope) ?? new Scope();
            analyze_lambda_body(lam, outer);
          }
        }
      }



      // 3. Keyword & `**kwargs` parameters (skip when calling external Vala `...` varargs)
      if (target.has_varargs || kw_args.size == 0) return;

      Ir.ParamDecl ? kw_rest_param = null;
      var kw_param_map = new Gee.HashMap<string, Ir.ParamDecl> ();

      foreach (var p in target.params) {
        if (p.is_keyword) kw_param_map[p.name] = p;

        if (p.is_keyword_rest) kw_rest_param = p;
      }

      foreach (var a in kw_args) {
        if (a is Ir.KeywordArgExpr) {
          var kw = (Ir.KeywordArgExpr) a;
          var val_t = kw.value.inferred_type;

          if (kw_param_map.has_key(kw.key)) {
            var p = kw_param_map[kw.key];

            if (val_t != null && val_t.kind != TypeKind.UNKNOWN) {
              if (p.is_explicit) {
                if (needs_cast(val_t, p.rb_type))  kw.value.cast_to = p.rb_type;
              }
              else {
                p.rb_type = RbType.unify(p.rb_type, val_t);

                if (needs_cast(val_t, p.rb_type))  kw.value.cast_to = p.rb_type;
              }
            }
          }
          else if (kw_rest_param != null && !kw_rest_param.is_explicit) {
            var cur_val_t = (kw_rest_param.rb_type.type_args.size >= 2)
                            ? kw_rest_param.rb_type.type_args.get(1)
                            : RbType.dyn();

            if (val_t != null && val_t.kind != TypeKind.UNKNOWN) {
              var unified_v = RbType.unify(cur_val_t, val_t);
              kw_rest_param.rb_type = RbType.hash_of(RbType.string(), unified_v);
            }
          }
        }
      }
    }
    
        private Ir.MethodDecl? last_resolved_method = null;


    internal ClassSymbol? resolve_class_symbol (string? raw_name) {
      if (raw_name == null || raw_name.length == 0) return null;
      string name = raw_name;
      int lt = name.index_of ("<");
      if (lt > 0) {
        name = name.substring (0, lt).strip();
      }
      if (symtab.classes.has_key(@"Ruby.$name")) return symtab.classes[@"Ruby.$name"];

      if (symtab.classes.has_key (name)) return symtab.classes[name];

      if (current_class != null && current_class.decl.namespace_name != null &&
          current_class.decl.namespace_name.length > 0) {
        var ns = current_class.decl.namespace_name;
        var q1 = @"$ns.$name";
        if (symtab.classes.has_key (q1)) return symtab.classes[q1];
        var ns_rb = ns.replace(".", "::");
        var q1_rb = @"$ns_rb::$name";
        if (symtab.classes.has_key (q1_rb)) return symtab.classes[q1_rb];

        int dot = ns.last_index_of (".");
        while (dot > 0) {
          ns = ns.substring (0, dot);
          var q2 = @"$ns.$name";
          if (symtab.classes.has_key (q2)) return symtab.classes[q2];
          var ns2_rb = ns.replace(".", "::");
          var q2_rb = @"$ns2_rb::$name";
          if (symtab.classes.has_key (q2_rb)) return symtab.classes[q2_rb];
          dot = ns.last_index_of (".");
        }

      }
      return null;
    }

    internal Ir.PropertyDecl? resolve_property(string start_class, string prop_name, Gee.HashSet<string>? visited = null) {
      var csym = resolve_class_symbol (start_class);
      if (csym == null) return null;
      var seen = visited ?? new Gee.HashSet<string> ();
      if (seen.contains (csym.decl.name)) return null;
      seen.add (csym.decl.name);

      if (csym.properties.has_key (prop_name)) {
        return csym.properties[prop_name];
      }

      foreach (var iface in csym.decl.interfaces) {
        var found = resolve_property (iface, prop_name, seen);
        if (found != null) return found;
      }

      if (csym.decl.super_class != null) {
        return resolve_property (csym.decl.super_class, prop_name, seen);
      }
      return null;
    }


    internal Ir.MethodDecl? resolve_method(RbType ? recv_type, string method_name) {
      ClassSymbol? start_sym = null;

      if (recv_type != null && recv_type.kind == TypeKind.CLASS && recv_type.class_name != null) {
        start_sym = resolve_class_symbol (recv_type.class_name);
      }
      else if (recv_type == null && current_class != null) {
        start_sym = current_class;
      }

      if (start_sym != null) {
        // When calling a bare helper inside `def self.foo`, check static_methods first
        if (recv_type == null && current_method != null && current_method.is_static) {
          var stat_m = find_static_in_hierarchy (start_sym, method_name);

          if (stat_m != null) return stat_m;
        }

        if (start_sym.methods.has_key (method_name))  return start_sym.methods[method_name];

        if (start_sym.signals.has_key (method_name))  return start_sym.signals[method_name];
        var inherited = find_in_hierarchy (start_sym, method_name, false) ?? find_in_hierarchy (start_sym, method_name, true);

        if (inherited != null) return inherited;
      }

      if (symtab.global_methods.has_key (method_name)) {
        return symtab.global_methods[method_name];
      }
      if (method_name.contains (".") && symtab.global_methods.has_key (@"Ruby.$method_name")) {
        return symtab.global_methods[@"Ruby.$method_name"];
      }
      
      return null;
    }



    internal bool needs_cast (RbType from, RbType to) {

      if (to.kind == TypeKind.INT && is_c_scalar_class(from)) return false;

      if (is_c_scalar_class(to) && from.kind == TypeKind.INT) return true;

      if (to.kind == TypeKind.DYNAMIC && from.kind != TypeKind.DYNAMIC) return true;

      if (from.kind == TypeKind.UNKNOWN || to.kind == TypeKind.UNKNOWN) return false;

      if (from.kind == TypeKind.NIL && to.is_nullable) return false;

      // Generic type parameters (e.g., `T`, `K`) accept any argument in Vala without casting
      if (to.kind == TypeKind.CLASS && to.class_name != null &&
          !is_c_scalar_class(to) && !to.class_name.contains(".") &&
          resolve_class_symbol(to.class_name) == null) {
        return false;
      }

      // Vala lambdas & method references convert implicitly to any matching delegate parameter
      if (from.kind == TypeKind.DELEGATE) return false;

      if (from.kind == to.kind && from.is_nullable == to.is_nullable && from.class_name == to.class_name) return false;
      return true;
    }

    // Field on TypeAnalyzer:
    private Gee.ArrayList<Ir.CallExpr> rest_calls = new Gee.ArrayList<Ir.CallExpr> ();

    // =========================================================================
    // CLEANUP: Promote any remaining UNKNOWN types to DYNAMIC (RbValue)
    // =========================================================================
    private void finalize_unknowns () {
      foreach (var csym in symtab.classes.values) {
        if (csym.decl.is_external) continue;

        foreach (var p in csym.decl.properties) {
          var backing_name = @"_$(p.name)";

          if (csym.fields.has_key(backing_name)) {
            var unified = RbType.unify(p.rb_type, csym.fields[backing_name].rb_type);
            p.rb_type = unified;
            csym.fields[backing_name].rb_type = unified;
          }

          if (p.rb_type.kind == TypeKind.UNKNOWN) p.rb_type.kind = TypeKind.DYNAMIC;
        }

        foreach (var f in csym.fields.values) {
          if (f.rb_type.kind == TypeKind.UNKNOWN) f.rb_type.kind = TypeKind.DYNAMIC;
        }

        foreach (var m in csym.decl.methods) {
          if (m.is_external) continue;

          foreach (var p in m.params) {
            if (p.rb_type.kind == TypeKind.UNKNOWN) p.rb_type.kind = TypeKind.DYNAMIC;
          }

          if (!m.is_constructor && m.return_type.kind == TypeKind.UNKNOWN) {
            m.return_type.kind = block_has_value_return(m.body) ? TypeKind.DYNAMIC : TypeKind.VOID;
          }

          if (m.body != null) {
            sync_returns_recursive(m.body, m);
          }
        }
      }

      foreach (var m in symtab.global_methods.values) {
        if (m.is_external) continue;

        foreach (var p in m.params) {
          if (p.rb_type.kind == TypeKind.UNKNOWN) p.rb_type.kind = TypeKind.DYNAMIC;
        }

        if (m.return_type.kind == TypeKind.UNKNOWN) {
          m.return_type.kind = block_has_value_return(m.body) ? TypeKind.DYNAMIC : TypeKind.VOID;
        }

        if (m.body != null) {
          sync_returns_recursive(m.body, m);
        }
      }
    }

    private bool block_has_value_return (Ir.Block? block) {
      if (block == null) return false;

      foreach (var s in block.statements) {
        if (s is Ir.ReturnStmt) {
          var ret = (Ir.ReturnStmt) s;

          if (ret.value != null && !(ret.value is Ir.LiteralExpr && ((Ir.LiteralExpr) ret.value).raw_value == "null")) {
            return true;
          }
        }
        else if (s is Ir.IfStmt) {
          var ifs = (Ir.IfStmt) s;

          if (block_has_value_return(ifs.then_block) || block_has_value_return(ifs.else_block)) {
            return true;
          }
        }
        else if (s is Ir.CaseStmt) {
          var cs = (Ir.CaseStmt) s;

          foreach (var br in cs.branches) {
            if (block_has_value_return(br.body))  return true;
          }

          if (block_has_value_return(cs.else_block))  return true;
        }
        else if (s is Ir.BeginRescueStmt) {
          var br = (Ir.BeginRescueStmt) s;

          if (block_has_value_return(br.try_block))  return true;

          foreach (var rc in br.rescues) {
            if (block_has_value_return(rc.body))  return true;
          }
        }
      }
      return false;
    }

  }
}
