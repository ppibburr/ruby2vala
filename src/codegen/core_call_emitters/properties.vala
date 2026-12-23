namespace Ruby2Vala.Codegen {
  public class PropertyCallEmitter : ValaEmitter.CallEmitter {
    construct {
      description = "Core PropertyCallEmitter\n   -- call emitting of properties.";

      self.connect((ref ctx) => {
        if (ctx.is_stopped) return ctx.emitted;

        // Bare property / field read inside a class (e.g., `title` -> `this.title`, `greeted` -> `this._greeted`)
        if (ctx.call.is_property_access && ctx.call.args.size == 0 && ctx.iface != null) {
          if (!ctx.emitter.is_auto_accessor_property(ctx.iface, ctx.call.method_name) &&
              ctx.emitter.resolve_is_backing_field(ctx.iface, ctx.call.method_name)) {
            return ctx.stop(@"this._$(ctx.call.sane_method_name)");
          }
          return ctx.stop(@"this.$(ctx.call.sane_method_name)");
        }
        return ctx.emitted;
      });

      receiver.connect((ref ctx) => {
        if (ctx.is_stopped) return ctx.emitted;

        // Gee.Map.Entry `.key` and `.value` properties (no `()`)
        var recv_t = (ctx.call.receiver != null) ? ctx.call.receiver.inferred_type : null;

        if (recv_t != null && recv_t.class_name == "Gee.Map.Entry" &&
            (ctx.call.method_name == "key" || ctx.call.method_name == "value") &&
            ctx.call.args.size == 0) {
          return ctx.stop(@"$(ctx.rcode).$(ctx.call.method_name)");
        }

        // Property getter access (e.g., `self.title` -> `this.title` without `()`)
        if (ctx.call.is_property_access && ctx.call.args.size == 0) {
          return ctx.stop(@"$(ctx.rcode).$(ctx.call.sane_method_name)");
        }

        if (ctx.call.method_name.has_suffix("=") && ctx.call.args.size == 1 &&
            ctx.call.method_name != "==" && ctx.call.method_name != "!=" &&
            ctx.call.method_name != "<=" && ctx.call.method_name != ">=") {
          var prop_name = ctx.call.sane_method_name.substring(0, ctx.call.sane_method_name.length - 1);
          var val = ctx.emitter.emit_expr(ctx.call.args.get(0));
          ctx.emitter.emit_pre_stmt(@"  $(ctx.rcode).$prop_name = $val;");
          return ctx.stop(val);
        }

        return ctx.emitted;
      });
    }
  }
}
