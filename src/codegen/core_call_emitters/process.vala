namespace Ruby2Vala.Codegen {
  public class ProcessCallEmitter : ValaEmitter.CallEmitter {
    construct {
      description = "Emits Process.pid -> Posix.getpid()";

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




