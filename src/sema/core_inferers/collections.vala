namespace Ruby2Vala.Sema {
  public class CollectionsCallInferer : CallInferer {
    private Gee.HashMap<RbType, Gee.ArrayList<Ir.Expr> > pushed_args = new Gee.HashMap<RbType, Gee.ArrayList<Ir.Expr> > ();

    construct {
      description = "CallInferer for collections of ArrayList<T> and T[]";

      infer.connect((ref ctx) => {
        if (ctx.is_stopped) return;

        var recv_type = ctx.recv_type;
        var call = ctx.call;

        if (recv_type != null && recv_type.kind == TypeKind.CLASS && recv_type.class_name != null &&
            recv_type.class_name.has_prefix("Gee.ArrayList") && call.method_name != "add") {
          var elem_t = RbType.dyn();
          int lt = recv_type.class_name.index_of("<");
          if (lt > 0 && recv_type.class_name.has_suffix(">")) {
            var inner = recv_type.class_name.substring(lt + 1, recv_type.class_name.length - lt - 2);
            inner = inner.replace("weak ", "").replace("unowned ", "").strip();
            elem_t = Ruby2Vala.Parser.YardMeta.parse_type(inner);
          }
          recv_type = RbType.array_of(elem_t);
        }

        if (recv_type != null && (recv_type.kind == TypeKind.DYNAMIC || recv_type.kind == TypeKind.UNKNOWN)) {
          if ((call.method_name == "include?" || call.method_name == "member?" || call.method_name == "contains") &&
              call.args.size == 1) {
            call.inferred_type = RbType.bool();
            ctx.stop(call.inferred_type);
            return;
          }
          if ((call.method_name == "length" || call.method_name == "size") && call.args.size == 0) {
            call.inferred_type = RbType.int64();
            ctx.stop(call.inferred_type);
            return;
          }
        }

        if (is_enumerable_object(recv_type)) return;

        // `.contains` / `.include?` on generic Gee.* classes (e.g. Gee.HashSet<string>)
        if (recv_type != null && recv_type.kind == TypeKind.CLASS &&
            recv_type.class_name != null && recv_type.class_name.has_prefix("Gee.") &&
            (call.method_name == "contains" || call.method_name == "include?") && call.args.size == 1) {
          call.inferred_type = RbType.bool();
          ctx.stop(call.inferred_type);
          return;
        }

        // Support .each on Array, Vala arrays (string[]), GLib.List<T>, GLib.SList<T>, and Gee.ArrayList<T>
        if (call.method_name == "each" && call.iterator_block != null && recv_type != null) {
          bool is_list_class = (recv_type.kind == TypeKind.CLASS && recv_type.class_name != null &&
                                (recv_type.class_name.has_prefix("GLib.List") ||
                                 recv_type.class_name.has_prefix("GLib.SList") ||
                                 recv_type.class_name.has_prefix("Gee.ArrayList")));

          if (recv_type.kind == TypeKind.ARRAY || recv_type.kind == TypeKind.VALA_ARRAY || is_list_class) {
            RbType elem_t = RbType.dyn();

            if (recv_type.kind == TypeKind.ARRAY || recv_type.kind == TypeKind.VALA_ARRAY) {
              if (recv_type.type_args.size > 0 && recv_type.type_args.get(0).kind != TypeKind.UNKNOWN) {
                elem_t = recv_type.type_args.get(0).copy();
              }
            }
            else if (is_list_class && recv_type.class_name != null) {
              int lt = recv_type.class_name.index_of("<");
              if (lt > 0 && recv_type.class_name.has_suffix(">")) {
                var inner = recv_type.class_name.substring(lt + 1, recv_type.class_name.length - lt - 2);
                inner = inner.replace("weak ", "").replace("unowned ", "").strip();
                elem_t = Ruby2Vala.Parser.YardMeta.parse_type(inner);
              }
            }

            var bscope = new Scope(ctx.scope);
            if (call.block_params.size > 0) {
              bscope.define_or_unify(call.block_params.get(0), elem_t);
            }
            ctx.analyzer.analyze_block(call.iterator_block, bscope, false);

            call.inferred_type = recv_type.copy();
            ctx.stop(call.inferred_type);
            return;
          }
        }

        // Blockless `arr.each` -> `RubyRuntime.Enumerator<T>`
        if (call.method_name == "each" && call.iterator_block == null && call.args.size == 0 && recv_type != null) {
          bool is_gee_list = (recv_type.kind == TypeKind.CLASS && recv_type.class_name != null &&
                              recv_type.class_name.has_prefix("Gee.ArrayList"));
          if (recv_type.kind == TypeKind.ARRAY || is_gee_list) {
            RbType elem_t = RbType.dyn();
            if (recv_type.kind == TypeKind.ARRAY && recv_type.type_args.size > 0 && recv_type.type_args.get(0).kind != TypeKind.UNKNOWN) {
              elem_t = recv_type.type_args.get(0).copy();
            } else if (is_gee_list && recv_type.class_name != null) {
              int lt = recv_type.class_name.index_of("<");
              if (lt > 0 && recv_type.class_name.has_suffix(">")) {
                var inner = recv_type.class_name.substring(lt + 1, recv_type.class_name.length - lt - 2);
                inner = inner.replace("weak ", "").replace("unowned ", "").strip();
                elem_t = Ruby2Vala.Parser.YardMeta.parse_type(inner);
              }
            }
            var et = elem_t.as_nullable().to_vala_type();
            call.inferred_type = new RbType(TypeKind.CLASS, @"RubyRuntime.Enumerator<$et>");
            ctx.stop(call.inferred_type);
            return;
          }
        }

        // 5. Collection operators & iterators on ArrayList<T> and T[]
        if (recv_type != null && (recv_type.kind == TypeKind.ARRAY || recv_type.kind == TypeKind.VALA_ARRAY)) {
          var elem_t = recv_type.type_args.size > 0 ? recv_type.type_args.get(0) : RbType.unknown();

          if (call.method_name == "<<" || call.method_name == "push" || call.method_name == "add") {
            if (call.args.size > 0) {
              var arg_expr = call.args.get(0);
              var arg_t = arg_expr.inferred_type.copy();
              arg_t.is_unowned = false;
              var next_elem = RbType.unify(elem_t, arg_t);

              if (recv_type.type_args.size > 0) {
                recv_type.type_args.set(0, next_elem);
              }
              else {
                recv_type.type_args.add(next_elem);
              }

              if (!pushed_args.has_key(recv_type)) {
                pushed_args[recv_type] = new Gee.ArrayList<Ir.Expr> ();
              }
              pushed_args[recv_type].add(arg_expr);

              if (next_elem.kind == TypeKind.DYNAMIC) {
                foreach (var prev_arg in pushed_args[recv_type]) {
                  if (ctx.analyzer.needs_cast(prev_arg.inferred_type, next_elem)) {
                    prev_arg.cast_to = next_elem;
                  }
                }
              }
              else if (ctx.analyzer.needs_cast(arg_t, next_elem)) {
                arg_expr.cast_to = next_elem;
              }
            }
            call.inferred_type = recv_type;
            ctx.stop(call.inferred_type);
            return;
          }

          if (call.method_name == "[]") {
            if (call.args.size == 1 && call.args.get(0) is Ir.RangeExpr) {
              call.inferred_type = (recv_type.kind == TypeKind.VALA_ARRAY)
                                   ? RbType.array_of(elem_t)
                                   : recv_type.copy();
              ctx.stop(call.inferred_type);
              return;
            }
            call.inferred_type = elem_t;
            ctx.stop(call.inferred_type);
            return;
          }


          if (call.method_name == "[]=" && call.args.size >= 2) {
            if (ctx.analyzer.needs_cast(call.args.get(1).inferred_type, elem_t)) {
              call.args.get(1).cast_to = elem_t;
            }
            call.inferred_type = elem_t;
            ctx.stop(call.inferred_type);
            return;
          }
          
          if (call.method_name == "to_h" && call.args.size == 0) {
            if (elem_t.kind == TypeKind.ARRAY || elem_t.kind == TypeKind.VALA_ARRAY) {
              var pair_elem_t = (elem_t.type_args.size > 0 && elem_t.type_args.get(0).kind != TypeKind.UNKNOWN)
                                ? elem_t.type_args.get(0).copy()
                                : RbType.dyn();
              call.inferred_type = RbType.hash_of(pair_elem_t, pair_elem_t);
            } else {
              call.inferred_type = RbType.hash_of(RbType.string(), RbType.dyn());
            }
            ctx.stop(call.inferred_type);
            return;
          }


          if (call.method_name == "length" || call.method_name == "size") {
            call.inferred_type = RbType.int64();
            ctx.stop(call.inferred_type);
            return;
          }

          if ((call.method_name == "contains" || call.method_name == "include?") && call.args.size == 1) {
            call.inferred_type = RbType.bool();
            ctx.stop(call.inferred_type);
            return;
          }

          if (call.method_name == "index" && call.args.size == 1 && call.iterator_block == null) {
            var arg0 = call.args.get(0);
            if (recv_type.type_args.size > 0 &&
                ctx.analyzer.needs_cast(arg0.inferred_type, recv_type.type_args.get(0))) {
              arg0.cast_to = recv_type.type_args.get(0);
            }
            var idx_t = RbType.int64();
            idx_t.is_nullable = true;
            call.inferred_type = idx_t;
            ctx.stop(idx_t);
            return;
          }

          if (call.method_name == "join" && call.args.size <= 1) {
            call.inferred_type = RbType.string();
            ctx.stop(call.inferred_type);
            return;
          }

          if ((call.method_name == "map" || call.method_name == "collect") && call.iterator_block != null) {
            var mapped_t = call.iterator_block.evaluated_type;

            if (mapped_t.kind == TypeKind.UNKNOWN || mapped_t.kind == TypeKind.VOID) mapped_t = RbType.dyn();
            call.inferred_type = (recv_type.kind == TypeKind.VALA_ARRAY)
                                 ? RbType.vala_array_of(mapped_t)
                                 : RbType.array_of(mapped_t);
            ctx.stop(call.inferred_type);
            return;
          }

          if ((call.method_name == "find_all" || call.method_name == "select" || call.method_name == "filter") && call.iterator_block != null) {
            call.inferred_type = recv_type;
            ctx.stop(call.inferred_type);
            return;
          }
        }
      });
    }
  }
}
