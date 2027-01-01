namespace Ruby2Vala.Codegen {
  public class LoopIterationCallEmitter : ValaEmitter.CallEmitter {
    private int _loop_id = 0;

    construct {
      description = "Emits n.times, each_with_index, and Range#each loops";

      receiver.connect((ref ctx) => {
        if (ctx.is_stopped) return ctx.emitted;

       // #.each -> Enumerator. bare each
       if (ctx.rkind == TypeKind.RANGE && ctx.call.method_name == "each" && ctx.call.iterator_block == null && ctx.receiver is Ir.RangeExpr) {
         var r = (Ir.RangeExpr) ctx.receiver;
         string start_code = ctx.emitter.emit_expr(r.start_expr);
         string end_code = ctx.emitter.emit_expr(r.end_expr);
         string excl = r.is_exclusive ? "true" : "false";
         return ctx.stop(@"RubyRuntime.Enumerator.from_range ($start_code, $end_code, $excl)");
       }


        if (ctx.call.iterator_block == null) return ctx.emitted;

        if (ctx.rkind == TypeKind.HASH) return ctx.emitted;

        // 1. `n.times { |i| ... }` -> `for (int64 i = 0; i < n; i++) { ... }`
        if (ctx.rkind == TypeKind.INT && ctx.call.method_name == "times") {
          int id = _loop_id++;
          string ivar = ctx.call.block_params.size > 0
                        ? escape_vala_ident(ctx.call.block_params.get(0))
                        : @"_times_$id";

          ctx.emitter.emit_pre_stmt(@"for (int64 $ivar = 0; $ivar < $(ctx.rcode); $ivar++) {");
          ctx.emitter.indent_level++;

          foreach (var s in ctx.call.iterator_block.statements) {
            ctx.emitter.emit_stmt(s);
          }
          ctx.emitter.indent_level--;
          ctx.emitter.emit_pre_stmt("}");

          return ctx.stop("");
        }

        // 2. `(a..b).each { |i| ... }` -> `for (int64 i = a; i <= b; i++) { ... }`
        if (ctx.rkind == TypeKind.RANGE && ctx.call.method_name == "each" && ctx.receiver is Ir.RangeExpr) {
          var r = (Ir.RangeExpr) ctx.receiver;
          int id = _loop_id++;
          string ivar = ctx.call.block_params.size > 0
                        ? escape_vala_ident(ctx.call.block_params.get(0))
                        : @"_range_$id";
          string start_code = ctx.emitter.emit_expr(r.start_expr);
          string end_code = ctx.emitter.emit_expr(r.end_expr);
          string op = r.is_exclusive ? "<" : "<=";

          ctx.emitter.emit_pre_stmt(@"for (int64 $ivar = $start_code; $ivar $op $end_code; $ivar++) {");
          ctx.emitter.indent_level++;

          foreach (var s in ctx.call.iterator_block.statements) {
            ctx.emitter.emit_stmt(s);
          }
          ctx.emitter.indent_level--;
          ctx.emitter.emit_pre_stmt("}");

          return ctx.stop("");
        }

        // 3. `arr.each_with_index { |val, i| ... }`
        if (ctx.call.method_name == "each_with_index") {
          int id = _loop_id++;
          string vvar = ctx.call.block_params.size > 0
                        ? escape_vala_ident(ctx.call.block_params.get(0))
                        : @"_item_$id";
          string ivar = ctx.call.block_params.size > 1
                        ? escape_vala_ident(ctx.call.block_params.get(1))
                        : @"_idx_$id";
          string counter = @"_each_idx_$id";

          ctx.emitter.emit_pre_stmt(@"int64 $counter = 0;");
          ctx.emitter.emit_pre_stmt(@"foreach (var $vvar in $(ctx.rcode)) {");
          ctx.emitter.indent_level++;
          ctx.emitter.emit_pre_stmt(@"int64 $ivar = $counter++;");

          foreach (var s in ctx.call.iterator_block.statements) {
            ctx.emitter.emit_stmt(s);
          }
          ctx.emitter.indent_level--;
          ctx.emitter.emit_pre_stmt("}");

          return ctx.stop("");
        }
        
        

        return ctx.emitted;
      });
    }
  }
}
