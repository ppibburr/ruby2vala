namespace Ruby2Vala.Codegen {
  public class StringCallEmitter : ValaEmitter.CallEmitter {
    construct {
      this.description = "String CallEmitter\n   -- string call emitting.";

      receiver.connect((ref ctx) => {
        if (ctx.is_stopped) return ctx.emitted;

        var call = ctx.call;
        var rkind = ctx.rkind;
        var rcode = ctx.rcode;
        var emitter = ctx.emitter;

        // String methods
        if (rkind == TypeKind.STRING) {
          if (call.args.size == 0) {
            if (call.method_name == "length" || call.method_name == "size") return ctx.stop(@"((int64) $rcode.length)");
            if (call.method_name == "empty?") return ctx.stop(@"($rcode.length == 0)");
            if (call.method_name == "upcase") return ctx.stop(@"$rcode.up ()");
            if (call.method_name == "downcase") return ctx.stop(@"$rcode.down ()");
            if (call.method_name == "strip" || call.method_name == "chomp") return ctx.stop(@"$rcode.strip ()");
            if (call.method_name == "lstrip") return ctx.stop(@"$rcode.chug ()");
            if (call.method_name == "rstrip") return ctx.stop(@"$rcode.chomp ()");
          }


          if (call.method_name == "split" && call.args.size == 1) {
            var sep = emitter.emit_expr(call.args.get(0));
            return ctx.stop(@"new Gee.ArrayList<string>.wrap ($rcode.split ($sep))");
          }

          if (call.method_name == "start_with?" && call.args.size == 1) {
            Ruby2Vala.debug(Ruby2Vala.debug_level(), "R2V", @"EMIT_START_WITH $rcode.has_prefix\n");
            return ctx.stop(@"$rcode.has_prefix ($(emitter.emit_expr (call.args.get (0))))");
          }

          if (call.method_name == "end_with?" && call.args.size == 1) {
            return ctx.stop(@"$rcode.has_suffix ($(emitter.emit_expr (call.args.get (0))))");
          }

          if (call.method_name == "include?" && call.args.size == 1) {
            return ctx.stop(@"$rcode.contains ($(emitter.emit_expr (call.args.get (0))))");
          }

          if (call.method_name == "rindex" && call.args.size == 1) {
            return ctx.stop(@"((int64) $rcode.last_index_of ($(emitter.emit_expr (call.args.get (0)))))");
          }

          if (call.method_name == "index" && call.args.size == 1) {
            return ctx.stop(@"RubyRuntime.string_index ($rcode, $(emitter.emit_expr (call.args.get (0))))");
          }

          if (call.method_name == "gsub" && call.args.size == 2) {
            var pat = emitter.emit_expr(call.args.get(0));
            var rep = emitter.emit_expr(call.args.get(1));
            return ctx.stop(@"$rcode.replace ($pat, $rep)");
          }
          
          if (call.method_name == "sub" && call.args.size == 2) {
            var pat = emitter.emit_expr(call.args.get(0));
            var rep = emitter.emit_expr(call.args.get(1));
            return ctx.stop(@"RubyRuntime.string_sub ($rcode, $pat, $rep)");
          }


          if (call.method_name == "[]" && call.args.size == 2) {
            var start = emitter.emit_expr(call.args.get(0));
            var len = emitter.emit_expr(call.args.get(1));
            return ctx.stop(@"$rcode.substring ((long) ($start), (long) ($len))");
          }

          // String range slicing: `str[a..b]` and `str[a...b]`
          if (call.method_name == "[]" && call.args.size == 1 && call.args.get(0) is Ir.RangeExpr) {
            var rng = (Ir.RangeExpr) call.args.get(0);
            var s_code = emitter.emit_expr(rng.start_expr);
            var e_code = emitter.emit_expr(rng.end_expr);
            var excl = rng.is_exclusive ? "true" : "false";
            return ctx.stop(@"RubyRuntime.string_slice ($rcode, $s_code, $e_code, $excl)");
          }

         if (call.method_name == "*" && call.args.size == 1) {
           var count_expr = call.args.get(0);
           var count_code = emitter.emit_expr(count_expr);
           return ctx.stop(@"RubyRuntime.string_repeat ($rcode, (int64) ($count_code))");
         }
         
        if (call.method_name == "<<" && call.args.size == 1) {
         var arg0 = call.args.get(0);
         var acode = emitter.emit_expr(arg0);
         string rhs = (arg0.inferred_type.kind == TypeKind.INT)
                      ? @"((unichar) ($acode)).to_string ()"
                      : ((arg0.inferred_type.kind == TypeKind.STRING) ? acode : @"($acode).to_string ()");
         if (call.receiver is Ir.VarRefExpr) {
           emitter.emit_pre_stmt(@"$rcode += $rhs;");
           return ctx.stop(rcode);
         }
         return ctx.stop(@"($rcode + $rhs)");
        }


          if (call.method_name == "%" && call.args.size == 1) {
            var arg = call.args.get(0);

            if (arg is Ir.ArrayExpr) {
              var arr = (Ir.ArrayExpr) arg;
              if (arr.elements.size == 0) {
                return ctx.stop(rcode);
              }
              var fargs = new Gee.ArrayList<string> ();
              foreach (var el in arr.elements) {
                el.cast_to = null;
                fargs.add(emitter.emit_expr(el));
              }
              return ctx.stop(@"$rcode.printf ($(string.joinv (", ", fargs.to_array ())))");
            }

            if (arg.inferred_type.kind == TypeKind.ARRAY) {
              var list_code = emitter.emit_expr(arg);
              var ekind = arg.inferred_type.element_type != null ? arg.inferred_type.element_type.kind : TypeKind.UNKNOWN;
              if (ekind == TypeKind.STRING) return ctx.stop(@"RubyRuntime.sprintf_strings ($rcode, $list_code)");
              if (ekind == TypeKind.INT)    return ctx.stop(@"RubyRuntime.sprintf_ints ($rcode, $list_code)");
              if (ekind == TypeKind.FLOAT)  return ctx.stop(@"RubyRuntime.sprintf_floats ($rcode, $list_code)");
              return ctx.stop(@"RubyRuntime.sprintf_list ($rcode, $list_code)");
            }
            var single_arg = emitter.emit_expr(arg);
            return ctx.stop(@"$rcode.printf ($single_arg)");
          }
        }

        return ctx.emitted;
      });
    }
  }
}
