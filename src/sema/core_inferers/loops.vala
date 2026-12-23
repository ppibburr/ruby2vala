namespace Ruby2Vala.Sema {
  public class LoopCallInferer : CallInferer {
    construct {
      description = "Infers block params for n.times, each_with_index, and Range#each";

      infer.connect((ref ctx) => {
        if (ctx.call.iterator_block == null || ctx.recv_type == null) return;

        // 1. `n.times { |i| ... }`
        if (ctx.recv_type.kind == TypeKind.INT && ctx.call.method_name == "times") {
          var bscope = new Scope(ctx.scope);

          if (ctx.call.block_params.size > 0) {
            bscope.define_or_unify(ctx.call.block_params.get(0), RbType.int64());
          }
          ctx.analyzer.analyze_block(ctx.call.iterator_block, bscope, false);
          ctx.stop(ctx.recv_type);
          return;
        }

        // 2. `(a..b).each { |i| ... }`
        if (ctx.recv_type.kind == TypeKind.RANGE && ctx.call.method_name == "each") {
          var bscope = new Scope(ctx.scope);

          if (ctx.call.block_params.size > 0) {
            bscope.define_or_unify(ctx.call.block_params.get(0), RbType.int64());
          }
          ctx.analyzer.analyze_block(ctx.call.iterator_block, bscope, false);
          ctx.stop(ctx.recv_type);
          return;
        }

        // 3. `arr.each_with_index { |val, i| ... }`
        if (ctx.call.method_name == "each_with_index") {
          var elem_t = ctx.recv_type.type_args.size > 0
                       ? ctx.recv_type.type_args.get(0)
                       : RbType.dyn();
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
      });
    }
  }
}
