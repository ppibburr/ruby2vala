namespace Ruby2Vala.Sema {
  public class CoreCallInferer : CallInferer {
    public static CoreCallInferer singleton;

    public void analyze_block(ref CallInferContext ctx) {
      var analyzer = ctx.analyzer;
      var recv_type = ctx.recv_type;
      var call = ctx.call;
      var current_class = analyzer.current_class;

      // 1. Bind block parameter types from receiver & analyze iterator block
      if (call.iterator_block != null) {
        var block_scope = new Scope(ctx.scope);

        if (recv_type != null && (recv_type.kind == TypeKind.ARRAY || recv_type.kind == TypeKind.VALA_ARRAY) && recv_type.type_args.size > 0) {
          if (call.block_params.size > 0) {
            block_scope.define_or_unify(call.block_params.get(0), recv_type.type_args.get(0));
          }
        }
        else if (recv_type != null && recv_type.kind == TypeKind.HASH && recv_type.type_args.size >= 2) {
          if (call.block_params.size >= 1) block_scope.define_or_unify(call.block_params.get(0), recv_type.type_args.get(0));

          if (call.block_params.size >= 2) block_scope.define_or_unify(call.block_params.get(1), recv_type.type_args.get(1));
        }

        if (call.block_rest_param != null) {
          var elem_t = (recv_type != null && (recv_type.kind == TypeKind.ARRAY || recv_type.kind == TypeKind.VALA_ARRAY) &&
                        call.block_params.size == 0 && recv_type.element_type != null)
                       ? recv_type.element_type
                       : RbType.dyn();
          block_scope.define_or_unify(call.block_rest_param, RbType.array_of(elem_t));
        }

        bool block_returns = (call.method_name == "map" || call.method_name == "collect" ||
                              call.method_name == "select" || call.method_name == "filter" || call.method_name == "find_all");
        analyzer.analyze_block(call.iterator_block, block_scope, block_returns);
      }
    }

    construct {
      singleton = this;

      infer.connect((ref ctx) => {
        if (ctx.inferred!=null) return;

        var analyzer = ctx.analyzer;
        var recv_type = ctx.recv_type;
        var call = ctx.call;
        var current_class = analyzer.current_class;
     
      if (recv_type != null &&
          (recv_type.kind == TypeKind.DYNAMIC ||
           recv_type.class_name == "RbValue" ||
           recv_type.class_name == "RubyRuntime.RbValue") &&
          (call.method_name == "is_string" || call.method_name == "is_string?" ||
           call.method_name == "is_int" || call.method_name == "is_int?" ||
           call.method_name == "is_float" || call.method_name == "is_float?" ||
           call.method_name == "is_bool" || call.method_name == "is_bool?" ||
           call.method_name == "is_nil" || call.method_name == "is_nil?") && call.args.size == 0) {
        ctx.stop(RbType.bool());
        return;
      }


        // Bare identifier inside a class: check property / backing ivar before zero-arg method call
        if (call.receiver == null && call.args.size == 0 && call.iterator_block == null && current_class != null) {
          var prop = analyzer.resolve_property(current_class.decl.name, call.method_name);

          if (prop != null) {
            call.is_property_access = true;
            call.inferred_type = prop.rb_type;
            ctx.stop(call.inferred_type);
            return;
          }

          // Check backing ivar (`_some_field`) if not a property
          var fname = @"_$(call.method_name)";
          var ftype = analyzer.resolve_field_type(current_class.decl.name, fname);

          if (ftype != null) {
            call.is_property_access = true;
            call.inferred_type = ftype;
            ctx.stop(call.inferred_type);
            return;
          }
          
                    // Fallback to `get_<name>()` if neither property, backing field, nor direct method/signal exists
          if (!call.method_name.has_prefix("get_") &&
              !call.method_name.has_suffix("?") && !call.method_name.has_suffix("!")) {
            var direct_m = analyzer.resolve_method(null, call.sane_method_name);
            if (direct_m == null) {
              var get_name = @"get_$(call.sane_method_name)";
              var get_m = analyzer.resolve_method(null, get_name);
              if (get_m != null && get_m.params.size == 0) {
                call.method_name = get_name;
                call.is_property_access = false;
                RbType? rt = null;
                if (analyzer.do_resolved(out rt, current_class, call, get_m, true, get_name)) {
                  ctx.stop(rt);
                  return;
                }
              }
            }
          }

        }

        // Propagate GObject / VAPI signal parameter types into `method(:sig).connect { |a_foo| ... }`
        // Generic: any call on a MethodRefExpr with a trailing LambdaExpr inherits the referenced method's param types
        // *MethodAsCallReceiverCallInferer*

        // 2. Built-in Kernel commands (puts, print, p)
        if (recv_type == null && (call.method_name == "puts" || call.method_name == "print" || call.method_name == "p")) {
          call.inferred_type = new RbType(TypeKind.VOID);
          ctx.stop(call.inferred_type);
          return;
        }
        
        // 2b. GObject construction helper: `Object(prop: val, ...)`
        // 1. `Object(prop: val, ...)` GObject construct helper
     if (call.receiver == null && call.method_name == "Object") {
       if (current_class != null) {
         foreach (var arg in call.args) {
           if (arg is Ir.KeywordArgExpr) {
             var kw = (Ir.KeywordArgExpr) arg;
             var prop = analyzer.resolve_property(current_class.decl.name, kw.key);
             if (prop != null) {
               var enum_kw = analyzer.try_coerce_enum_symbol(kw.value, prop.rb_type);
               if (enum_kw != null) kw.value = enum_kw;
             }
           }
         }
       }
       call.inferred_type = new RbType(TypeKind.VOID);
       ctx.stop(call.inferred_type);
       return;
     }
        
        
        
        // Compile-time `JSON.parse(str)`
        if (call.receiver is Ir.VarRefExpr && ((Ir.VarRefExpr) call.receiver).name == "JSON" &&
            call.method_name == "parse" && call.args.size == 1) {
          analyzer.ensure_package("json-glib-1.0");
          call.inferred_type = new RbType(TypeKind.CLASS, "RubyRuntime.JsonObject");
          ctx.stop(call.inferred_type);
          return;
        }
        
        // Dynamic indexing `rb_val[idx]`
        if (recv_type != null && recv_type.kind == TypeKind.DYNAMIC &&
            call.method_name == "[]" && call.args.size == 1) {
          var arg0 = call.args.get(0);
          if (analyzer.needs_cast(arg0.inferred_type, RbType.dyn())) {
            arg0.cast_to = RbType.dyn();
          }
          call.inferred_type = RbType.dyn();
          ctx.stop(call.inferred_type);
          return;
        }

        
        // `.to_json` on any user-defined class -> `Json.gobject_to_data`
        if (recv_type != null && recv_type.kind == TypeKind.CLASS && recv_type.class_name != null &&
            call.method_name == "to_json" && call.args.size == 0) {
          var csym = analyzer.resolve_class_symbol(recv_type.class_name);
          if (csym != null && !csym.is_interface && !csym.is_struct && !csym.is_enum &&
              !csym.decl.is_external && !csym.methods.has_key("to_json")) {
            analyzer.ensure_package("json-glib-1.0");
            csym.decl.is_gobject = true;
            if (!csym.decl.interfaces.contains("Json.Serializable")) {
              csym.decl.interfaces.add("Json.Serializable");
            }
            call.inferred_type = RbType.string();
            ctx.stop(call.inferred_type);
            return;
          }
        }

      // block_given?
      if (call.receiver == null && call.method_name == "block_given?" && call.args.size == 0) {
        call.inferred_type = RbType.bool();
        ctx.stop(RbType.bool());
        return;
      }


        // 3. Universal #to_xxx coercions & .to_json
        if (call.method_name == "to_s") {
          call.inferred_type = RbType.string();            ctx.stop(call.inferred_type); return;
        }

        if (call.method_name == "to_i") {
          call.inferred_type = RbType.int64();             ctx.stop(call.inferred_type); return;
        }

        if (call.method_name == "to_f") {
          call.inferred_type = new RbType(TypeKind.FLOAT); ctx.stop(call.inferred_type); return;
        }

        if (call.method_name == "to_json") {
          analyzer.ensure_package("json-glib-1.0");
          call.inferred_type = RbType.string();
          ctx.stop(call.inferred_type);
          return;
        }

        if (recv_type != null && recv_type.kind == TypeKind.INT && call.method_name == "chr" && call.args.size == 0) {
          call.inferred_type = RbType.string();
          ctx.stop(call.inferred_type);
          return;
        }

        if (call.method_name == "index") {
          var idx_t = RbType.int64();
          idx_t.is_nullable = true;
          call.inferred_type = idx_t;
          ctx.stop(call.inferred_type);
          return;
        }

        if ((call.method_name == "find" || call.method_name == "detect") &&
            call.iterator_block != null && recv_type != null && recv_type.type_args.size > 0) {
          var elem_t = recv_type.type_args.get(0);
          var bscope = new Scope(ctx.scope);

          if (call.block_params.size > 0) {
            var p_type = elem_t.copy();
            p_type.is_nullable = false;
            bscope.define_or_unify(call.block_params.get(0), p_type);
          }
          analyzer.analyze_block(call.iterator_block, bscope, true);
          call.inferred_type = elem_t.as_nullable();
          ctx.stop(call.inferred_type);
          return;
        }
        
        // 8b. Non-collection objects & structs: `obj[k]` / `obj[k] = v`
        if (recv_type != null && recv_type.kind == TypeKind.CLASS && recv_type.class_name != null) {
          var csym = analyzer.resolve_class_symbol(recv_type.class_name);

          // Check declared `get` / `set` methods first (including `def []` / `def []=`)
          if (call.method_name == "[]" && call.args.size == 1) {
            var get_m = analyzer.resolve_method(recv_type, "get");
            if (get_m != null && get_m.params.size == 1) {
              RbType? rt = null;
              if (analyzer.do_resolved(out rt, csym, call, get_m)) {
                ctx.stop(rt);
                return;
              }
            }

            // Struct field lookup fallback: `s[:field]`, `s["field"]`, or `s[0]`
            if (csym != null && csym.is_struct) {
              var arg0 = call.args.get(0);
              Ir.FieldDecl? matched_fd = null;

              if (arg0 is Ir.LiteralExpr && arg0.inferred_type.kind == TypeKind.STRING) {
                var fname = ((Ir.LiteralExpr) arg0).raw_value.replace("\"", "");
                if (csym.fields.has_key(fname)) matched_fd = csym.fields[fname];
              } else if (arg0 is Ir.LiteralExpr && arg0.inferred_type.kind == TypeKind.INT) {
                int idx = int.parse(((Ir.LiteralExpr) arg0).raw_value);
                if (idx >= 0 && idx < csym.decl.fields.size) {
                  matched_fd = csym.decl.fields.get(idx);
                }
              }

              if (matched_fd != null) {
                call.args.clear();
                call.is_property_access = true;
                call.method_name = matched_fd.name;
                call.inferred_type = matched_fd.rb_type.copy();
                ctx.stop(call.inferred_type);
                return;
              }

            }
          }

          if (call.method_name == "[]=" && call.args.size == 2) {
            var set_m = analyzer.resolve_method(recv_type, "set");
            if (set_m != null && set_m.params.size == 2) {
              RbType? rt = null;
              if (analyzer.do_resolved(out rt, csym, call, set_m)) {
                var ret_t = (rt.kind == TypeKind.VOID) ? call.args.get(1).inferred_type : rt;
                ctx.stop(ret_t);
                return;
              }
            }

            // Struct field assignment fallback: `s[:field] = v`, `s["field"] = v`, or `s[0] = v`
            if (csym != null && csym.is_struct) {
              var arg0 = call.args.get(0);
              var val_arg = call.args.get(1);
              Ir.FieldDecl? matched_fd = null;

              if (arg0 is Ir.LiteralExpr && arg0.inferred_type.kind == TypeKind.STRING) {
                var fname = ((Ir.LiteralExpr) arg0).raw_value.replace("\"", "");
                if (csym.fields.has_key(fname)) matched_fd = csym.fields[fname];
              } else if (arg0 is Ir.LiteralExpr && arg0.inferred_type.kind == TypeKind.INT) {
                int idx = int.parse(((Ir.LiteralExpr) arg0).raw_value);
                if (idx >= 0 && idx < csym.decl.fields.size) {
                  matched_fd = csym.decl.fields.get(idx);
                }
              }

if (matched_fd != null) {
                if (analyzer.needs_cast(val_arg.inferred_type, matched_fd.rb_type)) {
                  val_arg.cast_to = matched_fd.rb_type;
                }
                call.args.clear();
                call.args.add(val_arg);
                call.is_property_access = true;
                call.method_name = @"$(matched_fd.name)=";
                call.inferred_type = matched_fd.rb_type.copy();
                ctx.stop(call.inferred_type);
                return;
              }
            }
          }
        }
        
        if (call.method_name == "<=>" && call.args.size == 1) {
          var cmp_m = analyzer.resolve_method(recv_type, "_op_cmp");
          if (cmp_m != null) {
            call.resolved_method = cmp_m;
            call.inferred_type = cmp_m.return_type;
          } else {
            call.inferred_type = RbType.int64();
          }
          ctx.stop(call.inferred_type);
          return;
        }

        
                // 9. User-defined instance, namespace, or global method call
        Ir.MethodDecl? target_method = analyzer.resolve_method(recv_type, call.sane_method_name);
        if (target_method == null && call.receiver is Ir.VarRefExpr) {
          var ns_name = ((Ir.VarRefExpr) call.receiver).name;
          //stderr.printf("// 9. : ns, %s - call, %s\n", ns_name, call.sane_method_name);
          target_method = analyzer.resolve_method(null, @"$ns_name.$(call.sane_method_name)");
        }
        RbType? rt                   = null;

        if ((target_method!=null) && analyzer.do_resolved(out rt, null, call, target_method)) ctx.stop(rt);

      });
    }
  }
}
