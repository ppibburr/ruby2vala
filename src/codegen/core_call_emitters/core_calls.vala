namespace Ruby2Vala.Codegen {
  public class CoreCallEmitter : ValaEmitter.CallEmitter {
    construct {
      this.description = "Core CallEmitter\n   -- general call emitting.";

      self.connect((ref ctx) => {
        var call = ctx.call;
        var emitter = ctx.emitter;

        // 1. Kernel#puts, print, p -> stdout
        // 1. Kernel#puts, print, p -> stdout (supporting multi-arg, `k: expr` keywords, & `**kw` splats)
        if ((ctx.call.method_name == "puts" || ctx.call.method_name == "print" || ctx.call.method_name == "p")) {
          var suffix = (ctx.call.method_name == "print") ? "" : "\\n";

          if (ctx.call.args.size == 0) {
            return ctx.stop(@"stdout.printf (\"$suffix\")");
          }

          bool has_kw_or_multi = (ctx.call.args.size > 1);
          foreach (var a in ctx.call.args) {
            if (a is Ir.KeywordArgExpr || a is Ir.AssocSplatExpr) {
              has_kw_or_multi = true;
              break;
            }
          }

          if (!has_kw_or_multi) {
            var arg_str = ctx.emitter.emit_as_string(ctx.call.args.get(0));
            return ctx.stop(@"stdout.printf (\"%s$suffix\", $arg_str)");
          }

          var pos_parts = new Gee.ArrayList<string> ();
          var kw_items = new Gee.ArrayList<Ir.Expr> ();
          foreach (var a in ctx.call.args) {
            if (a is Ir.KeywordArgExpr || a is Ir.AssocSplatExpr) {
              kw_items.add(a);
            } else {
              pos_parts.add(ctx.emitter.emit_as_string(a));
            }
          }

          if (kw_items.size > 0) {
            var ksb = @"_kwsb_$(emitter.temp_counter++)";
            var kfirst = @"_kwfirst_$(emitter.temp_counter++)";
            emitter.emit_pre_stmt(@"var $ksb = new GLib.StringBuilder (\"{\");");
            emitter.emit_pre_stmt(@"bool $kfirst = true;");
            foreach (var item in kw_items) {
              if (item is Ir.KeywordArgExpr) {
                var kw = (Ir.KeywordArgExpr) item;
                var vstr = ctx.emitter.emit_as_string(kw.value);
                emitter.emit_pre_stmt(@"if (!$kfirst) $ksb.append (\", \"); $kfirst = false;");
                emitter.emit_pre_stmt(@"$ksb.append (\"$(kw.key): \"); $ksb.append ($vstr);");
              } else if (item is Ir.AssocSplatExpr) {
                var asp = (Ir.AssocSplatExpr) item;
                if (asp.expr != null) {
                  var mcode = ctx.emitter.emit_expr(asp.expr);
                  var mtmp = @"_kwm_$(emitter.temp_counter++)";
                  emitter.emit_pre_stmt(@"var $mtmp = $mcode;");
                  emitter.emit_pre_stmt(@"if ($mtmp != null) { foreach (var _e in $mtmp.entries) { if (!$kfirst) $ksb.append (\", \"); $kfirst = false; $ksb.append (@\"$$(_e.key): $$(_e.value)\"); } }");
                }
              }
            }
            emitter.emit_pre_stmt(@"$ksb.append (\"}\");");
            pos_parts.add(@"$ksb.str");
          }

          for (int i = 0; i < pos_parts.size - 1; i++) {
            emitter.emit_pre_stmt(@"stdout.printf (\"%s$suffix\", $(pos_parts.get (i)));");
          }
          var last_str = pos_parts.get(pos_parts.size - 1);
          return ctx.stop(@"stdout.printf (\"%s$suffix\", $last_str)");
        }


        if ((call.method_name == "sprintf" || call.method_name == "format") && call.args.size >= 1) {
          var fmt = emitter.emit_expr(call.args.get(0));
          var fargs = new Gee.ArrayList<string> ();

          for (int i = 1; i < call.args.size; i++) {
            fargs.add(emitter.emit_expr(call.args.get(i)));
          }

          if (fargs.size == 0) {
            return ctx.stop(fmt);
          }
          return ctx.stop(@"$fmt.printf ($(string.joinv (", ", fargs.to_array ())))");
        }

        // 1b. `Object(prop: val, ...)` -> `Object (prop: val, ...)`
        if (call.receiver == null && call.method_name == "Object") {
          var kv_parts = new Gee.ArrayList<string> ();
          foreach (var a in call.args) {
            if (a is Ir.KeywordArgExpr) {
              var kw = (Ir.KeywordArgExpr) a;
              var kname = Ruby2Vala.escape_vala_ident(kw.key);
              var vcode = emitter.emit_expr(kw.value);
              kv_parts.add(@"$kname: $vcode");
            }
          }
          return ctx.stop(@"Object ($(string.joinv (", ", kv_parts.to_array ())))");
        }

        // 1c. `typeof(Type)` -> `typeof (vala_type)`
        if (call.receiver == null && call.method_name == "typeof" && call.args.size == 1) {
          var arg = call.args.get(0);
          if (arg is Ir.VarRefExpr) {
            var raw_t = ((Ir.VarRefExpr) arg).name;
            var mapped = Ruby2Vala.Parser.YardMeta.parse_type(raw_t).to_vala_type();
            return ctx.stop(@"typeof ($mapped)");
          }
        }

        // 2. Bare call resolved to a mangled static method (e.g. `exist?(path)` inside `def self.exists?`)
        if (ctx.call.resolved_method != null && ctx.call.resolved_method.emit_name != null) {
          var args_code = ctx.emitter.emit_call_arg_list(ctx.call);
          return ctx.stop(@"$(ctx.call.resolved_method.emit_name) ($args_code)");
        }
        
        // block_given?
        if (call.receiver == null && call.method_name == "block_given?" && call.args.size == 0) {
          var bname = (emitter.current_method != null && emitter.current_method.block_param_name != null)
                      ? emitter.current_method.block_param_name
                      : null;
          return ctx.stop(bname != null ? @"($bname != null)" : "false");
        }


        return ctx.emitted;
      });

      receiver.connect((ref ctx) => {
        var call = ctx.call;
        var rkind = ctx.rkind;
        var rcode = ctx.rcode;
        var emitter = ctx.emitter;




        // Empty collection / typed array initializer: `Array[]`, `Hash[]`, `SomeType[]`
        // Empty collection / typed array initializer / `Hash[pairs]`: `Array[]`, `Hash[]`, `Hash[pairs]`, `SomeType[]`
        if (call.receiver is Ir.VarRefExpr && call.method_name == "[]" && call.resolved_method == null) {
          if (call.inferred_type.kind == TypeKind.HASH && call.args.size == 1) {
            var pairs_code = emitter.emit_expr(call.args.get(0));
            var htype = call.inferred_type.to_vala_type();
            var h_v = @"_hinit_$(emitter.temp_counter++)";
            emitter.emit_pre_stmt(@"var $h_v = new $htype ();");
            emitter.emit_pre_stmt(@"foreach (var _pair in $pairs_code) { if (_pair.size >= 2) $h_v.set (_pair.get (0), _pair.get (1)); }");
            return ctx.stop(h_v);
          }
          if (call.inferred_type.kind == TypeKind.ARRAY || call.inferred_type.kind == TypeKind.HASH) {
            return ctx.stop(@"new $(call.inferred_type.to_vala_type ()) ()");
          }
        }


        // Constructor on generic type expression: `Gee::HashSet[String].new(...)`, `Array[String].new(...)`, `Hash[String, Integer].new(...)`
        if (call.receiver is Ir.CallExpr && ((Ir.CallExpr) call.receiver).method_name == "[]") {
          var args = emitter.emit_call_arg_list(call);
          if (call.method_name == "new" &&
              (call.inferred_type.kind == TypeKind.ARRAY || call.inferred_type.kind == TypeKind.HASH)) {
            return ctx.stop(@"new $(call.inferred_type.to_vala_type ()) ($args)");
          }
          var gen_cls = (call.inferred_type.kind == TypeKind.CLASS &&
                         call.inferred_type.class_name != null &&
                         call.inferred_type.class_name.contains("<"))
                        ? call.inferred_type.class_name
                        : (call.receiver.inferred_type.class_name ?? rcode);
          if (call.method_name == "new") {
            return ctx.stop(@"new $gen_cls ($args)");
          }
          if (call.method_name.has_prefix("new_")) {
            var suffix = call.method_name.substring(4);
            return ctx.stop(@"new $gen_cls.$suffix ($args)");
          }
        }


        // Constructor ClassName.new(...) -> new ClassName(...)
        if (call.receiver is Ir.VarRefExpr) {

          
          var raw_name = ((Ir.VarRefExpr) call.receiver).name;
          var csym = emitter.symtab.classes.has_key(raw_name) ? emitter.symtab.classes[raw_name] : null;
          var cls_name = emitter.qualify_class_name(raw_name);




          if (call.method_name == "new") {
            var args = emitter.emit_call_arg_list(call);
            
            if (cls_name == "GLib.Object" && call.method_name == "new") {
              return ctx.stop(@"GLib.Object.new ($args)");
            }
            
            var emit_cls = (call.inferred_type.kind == TypeKind.CLASS &&
                            call.inferred_type.class_name != null &&
                            call.inferred_type.class_name.contains("<"))
                           ? call.inferred_type.class_name
                           : cls_name;
            if (csym != null && csym.is_struct) {
              return ctx.stop(@"$emit_cls ($args)");
            }
            return ctx.stop(@"new $emit_cls ($args)");
          }

          if (call.method_name.has_prefix("new_")) {
            var args = emitter.emit_call_arg_list(call);
            if (csym != null && csym.is_interface) {
              return ctx.stop(@"$cls_name.$(call.method_name) ($args)");
            }
            var suffix = call.method_name.substring(4);
            if (csym != null && csym.is_struct) {
              return ctx.stop(@"$cls_name.$suffix ($args)");
            }
            return ctx.stop(@"new $cls_name.$suffix ($args)");
          }
        }

        // Kernel#open(path).read -> GLib.FileUtils.get_contents
        if (ctx.call.method_name == "read" && ctx.call.receiver is Ir.CallExpr) {
          var inner = (Ir.CallExpr) call.receiver;

          if (inner.receiver == null && inner.method_name == "open" && inner.args.size == 1) {
            var tmp = @"_contents_$(emitter.temp_counter++)";
            var path_expr = emitter.emit_expr(inner.args.get(0));
            ctx.emitter.emit_pre_stmt(@"string $tmp; FileUtils.get_contents ($path_expr, out $tmp);");
            return ctx.stop(tmp);
          }
        }

        // Dynamic indexing `rb_val[idx]`
        if (rkind == TypeKind.DYNAMIC && call.method_name == "[]" && call.args.size == 1) {
          var idx_code = emitter.emit_expr(call.args.get(0));
          return ctx.stop(@"$rcode.@get ($idx_code)");
        }

        // Unary `-@` and `+@` on primitives vs classes
        if (call.args.size == 0 && (call.method_name == "-@" || call.method_name == "+@")) {
          string sign = (call.method_name == "-@") ? "-" : "+";
          if (rkind == TypeKind.INT || rkind == TypeKind.FLOAT ||
              Sema.TypeAnalyzer.is_c_scalar_class(ctx.receiver.inferred_type)) {
            return ctx.stop(@"($sign$rcode)");
          }
          if (rkind == TypeKind.DYNAMIC) {
            return ctx.stop(call.method_name == "-@" ? @"$rcode.neg ()" : rcode);
          }
          var op_fn = (call.method_name == "-@") ? "_op_neg" : "_op_pos";
          return ctx.stop(@"$rcode.$op_fn ()");
        }

        // Primitive #to_f / #to_s / #to_i / #chr
        if (call.method_name == "to_f") {
          if (rkind == TypeKind.FLOAT) return ctx.stop(rcode);
          if (rkind == TypeKind.INT) return ctx.stop(@"((double) $rcode)");
          if (rkind == TypeKind.CLASS && ctx.receiver.inferred_type.class_name != null) {
            var cname = ctx.receiver.inferred_type.class_name;
            if (cname == "double" || cname == "float") return ctx.stop(rcode);
            if (Sema.TypeAnalyzer.is_c_scalar_class(ctx.receiver.inferred_type)) return ctx.stop(@"((double) $rcode)");
          }
          if (rkind == TypeKind.STRING) return ctx.stop(@"double.parse ($rcode)");
          if (rkind == TypeKind.DYNAMIC) return ctx.stop(@"$rcode.to_f ()");
        }

        if (call.args.size == 0) {
          if (call.method_name == "to_s") {
            if (rkind == TypeKind.STRING) return ctx.stop(rcode);
            if (rkind == TypeKind.INT || rkind == TypeKind.FLOAT || rkind == TypeKind.BOOL) return ctx.stop(@"$rcode.to_string ()");
            if (rkind == TypeKind.DYNAMIC) return ctx.stop(@"$rcode.to_s ()");
            if (call.receiver != null && call.receiver.inferred_type.class_name == "GLib.Error") return ctx.stop(@"$rcode.message");
            if (call.receiver != null && call.receiver.inferred_type.class_name == "GLib.Bytes") {
              return ctx.stop(@"($rcode != null && $rcode.get_data () != null ? ((string) $rcode.get_data ()).ndup ($rcode.get_size ()) : \"\")");
            }

          }

          if (call.method_name == "to_i") {

            if (rkind == TypeKind.INT) return ctx.stop(rcode);
            if (rkind == TypeKind.FLOAT) return ctx.stop(@"((int64) $rcode)");
            if (rkind == TypeKind.STRING) return ctx.stop(@"int64.parse ($rcode)");
            if (rkind == TypeKind.DYNAMIC) return ctx.stop(@"$rcode.to_i ()");
          }

          if (call.method_name == "chr" &&
              (rkind == TypeKind.INT || rkind == TypeKind.CINT ||
               Sema.TypeAnalyzer.is_c_scalar_class(ctx.receiver.inferred_type))) {
            return ctx.stop(@"((char) $rcode).to_string ()");
          }

        }

        // Let PropertyCallEmitter handle property getters and setters (`obj.prop`, `obj.prop = val`)
        if (call.is_property_access ||
            (call.method_name != "[]=" && call.method_name.has_suffix("=") &&
             call.method_name != "==" && call.method_name != "!=" &&
             call.method_name != "<=" && call.method_name != ">=")) {
          return ctx.emitted;
        }

        if (call.method_name == "<=>" && call.args.size == 1 && call.resolved_method == null) {
          var rhs_code = emitter.emit_expr(call.args.get(0));
          if (call.receiver.inferred_type.kind == TypeKind.STRING) {
            return ctx.stop(@"((int64) strcmp ($(ctx.rcode), $rhs_code))");
          }
          return ctx.stop(@"((int64) (($(ctx.rcode) > $rhs_code ? 1 : 0) - ($(ctx.rcode) < $rhs_code ? 1 : 0)))");
        }



        // Static self.method() inside a static method
        var args_code = emitter.emit_call_arg_list(ctx.call);

        if (call.receiver is Ir.LiteralExpr && ((Ir.LiteralExpr) call.receiver).raw_value == "this" &&
            emitter.current_method != null && emitter.current_method.is_static && ctx.iface != null) {
          var target_name = (call.resolved_method != null && call.resolved_method.emit_name != null)
                            ? call.resolved_method.emit_name
                            : call.sane_method_name;
          return ctx.stop(@"$(ctx.iface.name).$target_name ($args_code)");
        }

        // General method call fallback
        // General method call fallback
        // General method call fallback
        string gen_call_suffix = "";
        if (call.call_type_args.size > 0) {
          var _cta = new string[call.call_type_args.size];
          for (int _ci = 0; _ci < call.call_type_args.size; _ci++) {
            _cta[_ci] = call.call_type_args[_ci];
          }
          gen_call_suffix = @"<$(string.joinv (", ", _cta))>";
        }
        var target_name = ((call.resolved_method != null && call.resolved_method.emit_name != null)
                          ? call.resolved_method.emit_name
                          : Sema.sanitize_rb_ident(call.method_name)) + gen_call_suffix;



        if (call.receiver is Ir.VarRefExpr) {
          var raw_recv = ((Ir.VarRefExpr) call.receiver).name;
          if (emitter.symtab.classes.has_key(raw_recv)) {
            var qname = emitter.qualify_class_name(raw_recv);
            return ctx.stop(@"$qname.$target_name ($args_code)");
          }
        }

        return ctx.stop(@"$rcode.$target_name ($args_code)");
      });
    }
  }
}

