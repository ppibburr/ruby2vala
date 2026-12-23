namespace Ruby2Vala.Codegen {
  public class JsonCallEmitter : ValaEmitter.CallEmitter {
    construct {
      this.description = "JsonCallEmitter\n   -- handles JSON.parse and .to_json serialization.";

      receiver.connect((ref ctx) => {
        if (ctx.is_stopped) return ctx.emitted;

        var call = ctx.call;
        var rkind = ctx.rkind;
        var rcode = ctx.rcode;
        var emitter = ctx.emitter;

        // 1. Compile-time `JSON.parse(str_or_json_obj)`
        if (call.receiver is Ir.VarRefExpr && ((Ir.VarRefExpr) call.receiver).name == "JSON" &&
            call.method_name == "parse" && call.args.size == 1) {
          var arg0 = call.args.get(0);
          var raw_arg = emitter.emit_expr(arg0);
          if (arg0.inferred_type.kind == TypeKind.CLASS &&
              (arg0.inferred_type.class_name == "RubyRuntime.JsonObject" ||
               arg0.inferred_type.class_name == "JsonObject")) {
            raw_arg = @"($raw_arg != null ? $raw_arg.to_s () : \"null\")";
          }

          var t = call.inferred_type;

          if (t.kind == TypeKind.CLASS && t.class_name != null &&
              t.class_name != "RubyRuntime.JsonObject" && t.class_name != "JsonObject") {
            return ctx.stop(@"(Json.gobject_from_data (typeof ($(t.class_name)), $raw_arg) as $(t.class_name))");
          }

          if (t.kind == TypeKind.ARRAY && t.type_args.size > 0 &&
              t.type_args.get(0).kind == TypeKind.CLASS && t.type_args.get(0).class_name != null) {
            var elem_cls = t.type_args.get(0).class_name;
            return ctx.stop(@"RubyRuntime.json_parse_array<$elem_cls> ($raw_arg)");
          }

          return ctx.stop(@"RubyRuntime.JsonObject.parse ($raw_arg)");
        }

        // 2. `.to_json` on user-defined classes -> `Json.gobject_to_data`
        if (rkind == TypeKind.CLASS && ctx.receiver.inferred_type.class_name != null &&
            call.method_name == "to_json" && call.args.size == 0) {
          var csym = emitter.symtab.classes.has_key(ctx.receiver.inferred_type.class_name)
                     ? emitter.symtab.classes[ctx.receiver.inferred_type.class_name]
                     : null;
          if (csym != null && !csym.is_interface && !csym.is_struct && !csym.is_enum &&
              !csym.decl.is_external && !csym.methods.has_key("to_json")) {
            var len_tmp = @"_jlen_$(emitter.temp_counter++)";
            emitter.emit_pre_stmt(@"size_t $len_tmp;");
            return ctx.stop(@"Json.gobject_to_data ($rcode, out $len_tmp)");
          }
        }

        // 3. Literal Hash.to_json & Array.to_json -> streamlined Json.Builder
        if (call.method_name == "to_json" && call.args.size == 0) {
          if (call.receiver is Ir.HashExpr) {
            return ctx.stop(emitter.emit_inline_hash_to_json((Ir.HashExpr) call.receiver));
          }
          if (call.receiver is Ir.ArrayExpr) {
            return ctx.stop(emitter.emit_inline_array_to_json((Ir.ArrayExpr) call.receiver));
          }
        }

        return ctx.emitted;
      });
    }
  }
}
