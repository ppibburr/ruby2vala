namespace Ruby2Vala {
  public class ExceptionCallEmitter : Codegen.ValaEmitter.CallEmitter {
    construct {
      this.description = "ExceptionCallEmitter\n  -- handle GLib.Error.message";

      receiver.connect((ref ctx) => {
        if (ctx.receiver.inferred_type.kind == TypeKind.CLASS &&
            ctx.receiver.inferred_type.class_name == "GLib.Error" &&
            ctx.call.method_name == "message" && ctx.call.args.size == 0) {
          return ctx.stop(@"$(ctx.rcode).message");
        }
        return ctx.emitted;
      });
    }
  }
}
