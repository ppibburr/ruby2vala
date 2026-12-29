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

      });
    }
  }
}
