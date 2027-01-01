namespace Ruby2Vala.Codegen {
  public class HashOperationCallEmitter : ValaEmitter.CallEmitter {
    construct {
      description = "Core HashOperationCallEmitter\n   -- emits [], []=, set, get, keys, values, each, has_key?, delete on Gee.HashMap.";

      receiver.connect((ref ctx) => {
        if (ctx.is_stopped) return ctx.emitted;

        var call = ctx.call;
        var emitter = ctx.emitter;
        var rcode = ctx.rcode;
        var recv_t = (call.receiver != null) ? call.receiver.inferred_type : null;

   // 0. `Gee.Map.Entry` `.key`, `.value`, `[0]`, and `[1]`
   if (ctx.rkind == TypeKind.CLASS && recv_t != null && recv_t.class_name != null &&
       recv_t.class_name.has_prefix("Gee.Map.Entry")) {
     if ((call.method_name == "key" || call.method_name == "value") && call.args.size == 0) {
       return ctx.stop(@"$rcode.$(call.method_name)");
     }
     if (call.method_name == "[]" && call.args.size == 1) {
       var idx_code = emitter.emit_expr(call.args.get(0));
       if (idx_code == "0") return ctx.stop(@"$rcode.key");
       if (idx_code == "1") return ctx.stop(@"$rcode.value");
     }
   }
   


        bool is_hash = (ctx.rkind == TypeKind.HASH) ||
                       (ctx.rkind == TypeKind.CLASS && recv_t != null &&
                        recv_t.class_name != null &&
                        recv_t.class_name.has_prefix("Gee.HashMap"));

        if (!is_hash) return ctx.emitted;

        // 1. `h[k] = v` or `h.set(k, v)` -> `h.set (k, v)`
        if ((call.method_name == "[]=" || call.method_name == "set") && call.args.size >= 2) {
          var k = emitter.emit_expr(call.args.get(0));
          var v = emitter.emit_expr(call.args.get(1));
          return ctx.stop(@"$rcode.set ($k, $v)");
        }

        // 2. `h[k]` or `h.get(k)` -> `h.get (k)`
        if ((call.method_name == "[]" || call.method_name == "get") && call.args.size >= 1) {
          var k = emitter.emit_expr(call.args.get(0));
          return ctx.stop(@"$rcode.get ($k)");
        }

        // 3. `h.key?(k)` / `h.has_key?(k)` / `h.include?(k)` -> `h.has_key (k)`
        if ((call.method_name == "key?" || call.method_name == "has_key?" ||
             call.method_name == "include?") && call.args.size >= 1) {
          var k = emitter.emit_expr(call.args.get(0));
          return ctx.stop(@"$rcode.has_key ($k)");
        }

        // 4. `h.delete(k)` -> `h.unset (k)`
        if (call.method_name == "delete" && call.args.size >= 1) {
          var k = emitter.emit_expr(call.args.get(0));
          return ctx.stop(@"$rcode.unset ($k)");
        }

        // 5. `h.length` / `h.size` -> `((int64) h.size)`
        if ((call.method_name == "length" || call.method_name == "size") && call.args.size == 0) {
          return ctx.stop(@"((int64) $rcode.size)");
        }

        // 6. `h.empty?` -> `$rcode.is_empty`
        if (call.method_name == "empty?" && call.args.size == 0) {
          return ctx.stop(@"$rcode.is_empty");
        }

        // 7. `keys`, `values`, `vala_keys`, `vala_values`, `entries`
        if (call.args.size == 0) {
          if (call.method_name == "keys") {
            var k_t = (recv_t != null && recv_t.type_args.size >= 1) ? recv_t.type_args.get(0) : RbType.dyn();
            var k_vtype = ValaEmitter.to_gee_elem_type(k_t);
            return ctx.stop(@"RubyRuntime.collection_to_list<$k_vtype> ($rcode.keys)");
          }

          if (call.method_name == "values") {
            var v_t = (recv_t != null && recv_t.type_args.size >= 2) ? recv_t.type_args.get(1) : RbType.dyn();
            var v_vtype = ValaEmitter.to_gee_elem_type(v_t);
            return ctx.stop(@"RubyRuntime.collection_to_list<$v_vtype> ($rcode.values)");
          }


          if (call.method_name == "vala_keys") {
            return ctx.stop(@"$rcode.keys");
          }

          if (call.method_name == "vala_values") {
            return ctx.stop(@"$rcode.values");
          }

          if (call.method_name == "entries") {
            return ctx.stop(@"$rcode.entries");
          }
        }

        // 7b. Blockless `h.each` / `h.each_pair` / `h.to_enum` -> `Enumerator<Gee.Map.Entry<K, V>>`
        if ((call.method_name == "each" || call.method_name == "each_pair" || call.method_name == "to_enum") &&
            call.iterator_block == null && call.args.size == 0) {
          var vtype = call.inferred_type.to_vala_type();
          return ctx.stop(@"new $vtype.from_gee ($rcode.entries.iterator ())");
        }


        // 8. `h.each { |k, v| ... }` / `h.each_pair { |k, v| ... }`
        if ((call.method_name == "each" || call.method_name == "each_pair") && call.iterator_block != null) {
          var entry_var = @"_entry_$(emitter.temp_counter++)";
          emitter.emit_line(@"foreach (var $entry_var in $rcode.entries) {");
          emitter.indent_level++;

          if (call.block_params.size >= 2) {
            var k_var = Ruby2Vala.escape_vala_ident(call.block_params.get(0));
            var v_var = Ruby2Vala.escape_vala_ident(call.block_params.get(1));
            emitter.emit_line(@"var $k_var = $entry_var.key;");
            emitter.emit_line(@"var $v_var = $entry_var.value;");
          }
          else if (call.block_params.size == 1) {
            var p_var = Ruby2Vala.escape_vala_ident(call.block_params.get(0));
            emitter.emit_line(@"var $p_var = $entry_var;");
          }

          foreach (var stmt in call.iterator_block.statements) {
            emitter.emit_stmt(stmt);
          }
          emitter.indent_level--;
          emitter.emit_line("}");
          return ctx.stop("");
        }

        return ctx.emitted;
      });
    }
  }
}
