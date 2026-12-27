namespace Ruby2Vala.Codegen {
  public class CoreCallEmitter : ValaEmitter.CallEmitter {
    construct {
      this.description = "Core CallEmitter\n   -- general call emitting.";

      self.connect((ref ctx) => {
        var call = ctx.call;
        var emitter = ctx.emitter;

        // 1. Kernel#puts, print, p -> stdout
        if ((ctx.call.method_name == "puts" || ctx.call.method_name == "print" || ctx.call.method_name == "p")) {
          var suffix = (ctx.call.method_name == "print") ? "" : "\\n";

          if (ctx.call.args.size == 0) {
            return ctx.stop(@"stdout.printf (\"$suffix\")");
          }
          var arg_str = ctx.emitter.emit_as_string(ctx.call.args.get(0));
          return ctx.stop(@"stdout.printf (\"%s$suffix\", $arg_str)");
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




        // Constructor on generic type expression: `Gee::HashSet[String].new(...)`
        if (call.receiver is Ir.CallExpr && ((Ir.CallExpr) call.receiver).method_name == "[]") {
          var gen_cls = (call.inferred_type.kind == TypeKind.CLASS &&
                         call.inferred_type.class_name != null &&
                         call.inferred_type.class_name.contains("<"))
                        ? call.inferred_type.class_name
                        : (call.receiver.inferred_type.class_name ?? rcode);
          var args = emitter.emit_call_arg_list(call);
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
        var target_name = (call.resolved_method != null && call.resolved_method.emit_name != null)
                          ? call.resolved_method.emit_name
                          : Sema.sanitize_rb_ident(call.method_name);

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

