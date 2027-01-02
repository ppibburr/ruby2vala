namespace Ruby2Vala.Codegen {
  public class ProcessCallEmitter : ValaEmitter.CallEmitter {
    construct {
      description = "Emits Process.pid, exit, exit!, and at_exit";

      self.connect((ref ctx) => {
        if (ctx.is_stopped) return ctx.emitted;

        if (ctx.call.method_name == "exit" && ctx.call.args.size <= 1) {
          string code = ctx.call.args.size == 1
                        ? @"(int) ($(ctx.emitter.emit_expr(ctx.call.args.get(0))))"
                        : "0";
          return ctx.stop(@"RubyRuntime.exit ($code)");
        }

        if (ctx.call.method_name == "exit!" && ctx.call.args.size <= 1) {
          string code = ctx.call.args.size == 1
                        ? @"(int) ($(ctx.emitter.emit_expr(ctx.call.args.get(0))))"
                        : "1";
          return ctx.stop(@"RubyRuntime.exit_bang ($code)");
        }

        if (ctx.call.method_name == "at_exit" && ctx.call.iterator_block != null && ctx.call.args.size == 0) {
          ctx.emitter.emit_pre_stmt("RubyRuntime.at_exit (() => {");
          foreach (var s in ctx.call.iterator_block.statements) {
            ctx.emitter.emit_stmt_into_pre_stmts(s, 1);
          }
          ctx.emitter.emit_pre_stmt("});");
          return ctx.stop("");
        }

        return ctx.emitted;
      });

      receiver.connect((ref ctx) => {
        if (ctx.is_stopped) return ctx.emitted;

        if (ctx.rcode == "Process" && ctx.call.method_name == "pid" && ctx.call.args.size == 0) {
          return ctx.stop("((int64) Posix.getpid ())");
        }
        return ctx.emitted;
      });
    }
  }
}
