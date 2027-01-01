namespace Ruby2Vala.Sema {
  public class LoopCallInferer : CallInferer {
    construct {
      description = "Infers block params for n.times, each_with_index, Enumerator#with_index, and Range#each";

      infer.connect((ref ctx) => {
        if (ctx.recv_type == null) return;

        // 1. `n.times { |i| ... }`
        if (ctx.call.iterator_block != null && ctx.recv_type.kind == TypeKind.INT && ctx.call.method_name == "times") {
          var bscope = new Scope(ctx.scope);

          if (ctx.call.block_params.size > 0) {
            bscope.define_or_unify(ctx.call.block_params.get(0), RbType.int64());
          }
          ctx.analyzer.analyze_block(ctx.call.iterator_block, bscope, false);
          ctx.stop(ctx.recv_type);
          return;
        }

        // 2. `(a..b).each` (with or without block)
        if (ctx.recv_type.kind == TypeKind.RANGE && ctx.call.method_name == "each") {
          if (ctx.call.iterator_block == null && ctx.call.args.size == 0) {
            ctx.stop(new RbType(TypeKind.CLASS, "RubyRuntime.Enumerator<int64?>"));
            return;
          }
          if (ctx.call.iterator_block != null) {
            var bscope = new Scope(ctx.scope);
            if (ctx.call.block_params.size > 0) {
              bscope.define_or_unify(ctx.call.block_params.get(0), RbType.int64());
            }
            ctx.analyzer.analyze_block(ctx.call.iterator_block, bscope, false);
            ctx.stop(ctx.recv_type);
            return;
          }
        }

        /*if (ctx.call.iterator_block == null &&
            (ctx.call.method_name == "each_with_index" ||
             (ctx.call.method_name == "with_index"))) {
          stderr.printf("WITH_INDEX: matched - not Enumerable<G>\n");
        }*/

                // 3. `arr.each_with_index { |val, i| ... }` & `enum.with_index { |val, i| ... }`
        if (ctx.call.method_name == "each_with_index" ||
            (ctx.call.method_name == "with_index" && is_enumerable_object(ctx.recv_type))) {
          Ir.LambdaExpr? lam = null;
          if (ctx.call.args.size == 1 && ctx.call.args.get(0) is Ir.LambdaExpr) {
            lam = (Ir.LambdaExpr) ctx.call.args.get(0);
          }
          if (ctx.call.iterator_block != null || lam != null) {
            var elem_t = RbType.dyn();
            if (ctx.recv_type.type_args.size > 0) {
              elem_t = ctx.recv_type.type_args.get(0);
            } else if (ctx.recv_type.kind == TypeKind.CLASS && ctx.recv_type.class_name != null) {
              int lt = ctx.recv_type.class_name.index_of("<");
              if (lt > 0 && ctx.recv_type.class_name.has_suffix(">")) {
                var inner = ctx.recv_type.class_name.substring(lt + 1, ctx.recv_type.class_name.length - lt - 2);
                inner = inner.replace("weak ", "").replace("unowned ", "").strip();
                elem_t = Ruby2Vala.Parser.YardMeta.parse_type(inner);
              }
            }

            if (lam != null) {
              if (lam.params.size > 0) lam.params.get(0).rb_type = elem_t;
              if (lam.params.size > 1) lam.params.get(1).rb_type = RbType.int64();
              var outer = (lam.captured_scope as Scope) ?? ctx.scope;
              ctx.analyzer.analyze_lambda_body(lam, outer);
              ctx.stop(new RbType(TypeKind.VOID));
              return;
            } else if (ctx.call.iterator_block != null) {
              var bscope = new Scope(ctx.scope);
              if (ctx.call.block_params.size > 0) {
                bscope.define_or_unify(ctx.call.block_params.get(0), elem_t);
              }
              if (ctx.call.block_params.size > 1) {
                bscope.define_or_unify(ctx.call.block_params.get(1), RbType.int64());
              }
              ctx.analyzer.analyze_block(ctx.call.iterator_block, bscope, false);
              ctx.stop(ctx.recv_type);
              return;
            }
          }
        }
        
        // 3b. `enum.map`, `enum.find`, `enum.select`, `enum.reject`, `enum.all?`, `enum.any?`, `enum.none?`, `enum.each`
        if (is_enumerable_object(ctx.recv_type) &&
            (ctx.call.method_name == "map" || ctx.call.method_name.has_prefix("map<") ||
             ctx.call.method_name == "collect" ||
             ctx.call.method_name == "find" || ctx.call.method_name == "detect" ||
             ctx.call.method_name == "select" || ctx.call.method_name == "filter" ||
             ctx.call.method_name == "find_all" || ctx.call.method_name == "reject" ||
             ctx.call.method_name == "all?" || ctx.call.method_name == "any?" ||
             ctx.call.method_name == "none?" || ctx.call.method_name == "each")) {
          Ir.LambdaExpr? lam = null;
          if (ctx.call.args.size == 1 && ctx.call.args.get(0) is Ir.LambdaExpr) {
            lam = (Ir.LambdaExpr) ctx.call.args.get(0);
          }
          if (ctx.call.iterator_block != null || lam != null) {
            var elem_t = RbType.dyn();
            if (ctx.recv_type.type_args.size > 0) {
              elem_t = ctx.recv_type.type_args.get(0);
            } else if (ctx.recv_type.kind == TypeKind.CLASS && ctx.recv_type.class_name != null) {
              int lt = ctx.recv_type.class_name.index_of("<");
              if (lt > 0 && ctx.recv_type.class_name.has_suffix(">")) {
                var inner = ctx.recv_type.class_name.substring(lt + 1, ctx.recv_type.class_name.length - lt - 2);
                inner = inner.replace("weak ", "").replace("unowned ", "").strip();
                elem_t = Ruby2Vala.Parser.YardMeta.parse_type(inner);
              }
            }

            if (lam != null) {
              if (lam.params.size > 0) lam.params.get(0).rb_type = elem_t;
              var outer = (lam.captured_scope as Scope) ?? ctx.scope;
              ctx.analyzer.analyze_lambda_body(lam, outer);

              if (ctx.call.method_name == "map" || ctx.call.method_name.has_prefix("map<") || ctx.call.method_name == "collect") {
                var out_t = (lam.return_type != null && lam.return_type.kind != TypeKind.UNKNOWN && lam.return_type.kind != TypeKind.VOID)
                            ? lam.return_type.copy()
                            : RbType.dyn();
                ctx.call.method_name = @"map<$(out_t.to_generic_arg())>";
                ctx.stop(RbType.array_of(out_t));
                return;
              }

              if (ctx.call.method_name == "find" || ctx.call.method_name == "detect") {
                ctx.stop(elem_t.as_nullable());
                return;
              }
              if (ctx.call.method_name == "all?" || ctx.call.method_name == "any?" || ctx.call.method_name == "none?") {
                ctx.stop(RbType.bool());
                return;
              }
              if (ctx.call.method_name == "each") {
                ctx.stop(ctx.recv_type);
                return;
              }
              ctx.stop(RbType.array_of(elem_t));
              return;
            }
          }
        }


      });
    }
  }
}
