namespace Ruby2Vala {
  public class Sema.HashCallInferer : Sema.CallInferer {
    construct {
      description = "Unifies dynamic Hash<K, V> type arguments on []=, set, [], keys, values, and each";

      infer.connect((ref ctx) => {
        if (ctx.is_stopped) return;

        var recv_type = ctx.recv_type;
        var call = ctx.call;

        bool is_hash_kind = (recv_type != null && recv_type.kind == TypeKind.HASH);
        bool is_gee_map = (recv_type != null && recv_type.kind == TypeKind.CLASS &&
                           recv_type.class_name != null &&
                           recv_type.class_name.has_prefix("Gee.HashMap"));

   if (recv_type != null && recv_type.kind == TypeKind.CLASS && recv_type.class_name != null &&
       recv_type.class_name.has_prefix("Gee.Map.Entry")) {
     if (call.method_name == "key" && call.args.size == 0) {
       call.inferred_type = (recv_type.type_args.size >= 1) ? recv_type.type_args.get(0) : RbType.dyn();
       ctx.stop(call.inferred_type);
       return;
     }
     if (call.method_name == "value" && call.args.size == 0) {
       call.inferred_type = (recv_type.type_args.size >= 2) ? recv_type.type_args.get(1) : RbType.dyn();
       ctx.stop(call.inferred_type);
       return;
     }
     if (call.method_name == "[]" && call.args.size == 1 && call.args.get(0) is Ir.LiteralExpr) {
       var idx_str = ((Ir.LiteralExpr) call.args.get(0)).raw_value;
       if (idx_str == "0") {
         call.inferred_type = (recv_type.type_args.size >= 1) ? recv_type.type_args.get(0) : RbType.dyn();
         ctx.stop(call.inferred_type);
         return;
       }
       
       if (idx_str == "1") {
         call.inferred_type = (recv_type.type_args.size >= 2) ? recv_type.type_args.get(1) : RbType.dyn();
         ctx.stop(call.inferred_type);
         return;
       }
     }
   }

        if (!is_hash_kind && !is_gee_map) return;

        if (recv_type != null && recv_type.kind == TypeKind.CLASS && recv_type.class_name == "Gee.Map.Entry" && call.args.size == 0) {
          if (call.method_name == "key") {
            call.inferred_type = (recv_type.type_args.size >= 1) ? recv_type.type_args.get(0) : RbType.dyn();
            ctx.stop(call.inferred_type);
          }

          if (call.method_name == "value") {
            call.inferred_type = (recv_type.type_args.size >= 2) ? recv_type.type_args.get(1) : RbType.dyn();
            ctx.stop(call.inferred_type);
          }

          if (ctx.is_stopped) return;
        }

        // Determine current K and V types
        RbType cur_k = RbType.unknown();
        RbType cur_v = RbType.unknown();

        if (is_hash_kind) {
          while (recv_type.type_args.size < 2) {
            recv_type.type_args.add(RbType.unknown());
          }
          cur_k = recv_type.type_args.get(0);
          cur_v = recv_type.type_args.get(1);
        }
        else if (is_gee_map && recv_type.class_name.contains("RbValue")) {
          cur_v = RbType.dyn();
        }

        // 1. `h[k] = v` or `h.set(k, v)`
        // 1. `h[k] = v` or `h.set(k, v)` -> Vala `h.set (k, v)` returns `void`
        if ((call.method_name == "[]=" || call.method_name == "set") && call.args.size >= 2) {
          var k_arg = call.args.get(0);
          var v_arg = call.args.get(1);

          var next_k = RbType.unify(cur_k, k_arg.inferred_type);
          var next_v = RbType.unify(cur_v, v_arg.inferred_type);

          if (is_hash_kind) {
            recv_type.type_args.set(0, next_k);
            recv_type.type_args.set(1, next_v);
          }

          if (next_v.kind == TypeKind.DYNAMIC && v_arg.inferred_type.kind != TypeKind.DYNAMIC) {
            v_arg.cast_to = RbType.dyn();
          }
          else if (ctx.analyzer.needs_cast(v_arg.inferred_type, next_v)) {
            v_arg.cast_to = next_v;
          }

          ctx.stop(new RbType(TypeKind.VOID));
          return;
        }

        // 2. `h[k]` or `h.get(k)`
        if ((call.method_name == "[]" || call.method_name == "get") && call.args.size >= 1) {
          var val_t = cur_v.copy();

          if (val_t.kind == TypeKind.UNKNOWN) {
            val_t = RbType.dyn();
          }
          val_t.is_nullable = true;
          ctx.stop(val_t);
          return;
        }

        // 3. `h.key?(k)` / `h.has_key?(k)` / `h.include?(k)` / `h.member?(k)` -> bool
        if ((call.method_name == "key?" || call.method_name == "has_key?" ||
             call.method_name == "include?" || call.method_name == "member?") && call.args.size >= 1) {
          ctx.stop(RbType.bool());
          return;
        }

        // 4. `h.empty?` -> bool | `h.length` / `h.size` -> int64
        if (call.method_name == "empty?" && call.args.size == 0) {
          ctx.stop(RbType.bool());
          return;
        }
        if ((call.method_name == "length" || call.method_name == "size") && call.args.size == 0) {
          ctx.stop(RbType.int64());
          return;
        }

        // 5. `h.delete(k)` -> V?
        if (call.method_name == "delete" && call.args.size >= 1) {
          var del_t = cur_v.kind == TypeKind.UNKNOWN ? RbType.dyn() : cur_v.copy();
          del_t.is_nullable = true;
          ctx.stop(del_t);
          return;
        }


        var k_t = (recv_type.type_args.size >= 1) ? recv_type.type_args.get(0) : RbType.dyn();
        var v_t = (recv_type.type_args.size >= 2) ? recv_type.type_args.get(1) : RbType.dyn();

        if (k_t.kind == TypeKind.UNKNOWN) k_t = RbType.dyn();

        if (v_t.kind == TypeKind.UNKNOWN) v_t = RbType.dyn();

        if (call.method_name == "keys" && call.args.size == 0) {
          ctx.stop(RbType.array_of(k_t));
          return;
        }

        if (call.method_name == "values" && call.args.size == 0) {
          ctx.stop(RbType.array_of(v_t));
          return;
        }

        if (call.method_name == "vala_keys" && call.args.size == 0) {
          var set_t = new RbType(TypeKind.CLASS, "Gee.Set");
          set_t.type_args.add(k_t);
          ctx.stop(set_t);
          return;
        }

        if (call.method_name == "vala_values" && call.args.size == 0) {
          var col_t = new RbType(TypeKind.CLASS, "Gee.Collection");
          col_t.type_args.add(v_t);
          ctx.stop(col_t);
          return;
        }

        if (call.method_name == "entries" && call.args.size == 0) {
          var entry_t = new RbType(TypeKind.CLASS, "Gee.Map.Entry");
          entry_t.type_args.add(k_t);
          entry_t.type_args.add(v_t);
          var set_t = new RbType(TypeKind.CLASS, "Gee.Set");
          set_t.type_args.add(entry_t);
          ctx.stop(set_t);
          return;
        }

        if ((call.method_name == "each" || call.method_name == "each_pair" || call.method_name == "to_enum") &&
            call.iterator_block == null && call.args.size == 0) {
          var k_vala = k_t.to_generic_arg();
          var v_vala = v_t.to_generic_arg();

          var entry_t = new RbType(TypeKind.CLASS, @"Gee.Map.Entry<$k_vala,$v_vala>");
          entry_t.type_args.add(k_t);
          entry_t.type_args.add(v_t);
          var enum_t = new RbType(TypeKind.CLASS, @"RubyRuntime.Enumerator<Gee.Map.Entry<$k_vala,$v_vala>>");
          enum_t.type_args.add(entry_t);
          ctx.stop(enum_t);
          return;
        }


        if ((call.method_name == "each" || call.method_name == "each_pair") && call.iterator_block != null) {
          var bscope = new Scope(ctx.scope);

          if (call.block_params.size >= 2) {
            bscope.define_or_unify(call.block_params.get(0), k_t);
            bscope.define_or_unify(call.block_params.get(1), v_t);
          }
          else if (call.block_params.size == 1) {
            var entry_t = new RbType(TypeKind.CLASS, "Gee.Map.Entry");
            entry_t.type_args.add(k_t);
            entry_t.type_args.add(v_t);
            bscope.define_or_unify(call.block_params.get(0), entry_t);
          }
          ctx.analyzer.analyze_block(call.iterator_block, bscope, false);
          ctx.stop(recv_type);
          return;
        }
      });
    }
  }
}
