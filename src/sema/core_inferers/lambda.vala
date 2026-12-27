namespace Ruby2Vala.Sema {
  class LastArgLambdaInjectionCallInferer : CallInferer {
    construct {
      infer.connect((ref ctx) => {
        if (ctx.is_stopped) return;

        var symtab = ctx.analyzer.symtab;
        var recv_type = ctx.recv_type;
        var call = ctx.call;
        var current_class = ctx.analyzer.current_class;
        var analyzer = ctx.analyzer;
        var scope = ctx.scope;

        // *LastArgLambdaInjectionCallInferer*
        // Any non-collection call with a `{ |...| ... }` block injects that block as a final LambdaExpr argument!
        bool is_inlined_iter = (call.method_name == "each" || call.method_name == "each_with_index" ||     // do not match each_pair ... (or: run before collections, after hash ?)
                                call.method_name == "times" || call.method_name == "map" ||
                                call.method_name == "collect" || call.method_name == "select" ||
                                call.method_name == "filter" || call.method_name == "find_all" || call.method_name == "find" || call.method_name == "detect");

        if (call.iterator_block != null && !is_inlined_iter && call.method_name!="each_pair") {
          var lam = new Ir.LambdaExpr();

          foreach (var bp in call.block_params) {
            var p     = new Ir.ParamDecl();
            p.name    = bp;
            p.rb_type = RbType.unknown();

            lam.params.add(p);
          }

          if (call.block_rest_param != null) {
            var rp = new Ir.ParamDecl();
            rp.name = call.block_rest_param;
            rp.is_rest = true;
            rp.rb_type = RbType.array_of(RbType.dyn());
            lam.params.add(rp);
          }
         // stderr.printf("LAMBDA_RET_TO_KEEP_GREP_PATTERN_RET: call.method_name: %s - call.resolved_method.name: %s\n", call.method_name, call.resolved_method.name);
          lam.body = call.iterator_block;
          lam.inferred_type = RbType.unknown();
          call.args.add(lam);
          call.iterator_block = null;
          if (call.resolved_method != null) {
            ctx.analyzer.propagate_call_args_list(call.args, call.resolved_method);
          }

        }

        // NO CTX.STOP!

        return;
      });
    }
  }
}
