namespace Ruby2Vala.Sema {
  public class PropertyCallInferer : CallInferer {
    construct {
      description = "Resolves class/VAPI property getters, setters, and Gee.Map.Entry .key/.value";

      infer.connect((ref ctx) => {
        var recv_type = ctx.recv_type;
        var call = ctx.call;

        if (recv_type == null || recv_type.kind != TypeKind.CLASS || recv_type.class_name == null) {
          return;
        }

        // 1. Gee.Map.Entry `.key` and `.value` properties
        if (recv_type.class_name == "Gee.Map.Entry" && call.args.size == 0) {
          if (call.method_name == "key") {
            call.is_property_access = true;
            var k_t = (recv_type.type_args.size >= 1) ? recv_type.type_args.get(0) : RbType.dyn();
            ctx.stop(k_t);
            return;
          }

          if (call.method_name == "value") {
            call.is_property_access = true;
            var v_t = (recv_type.type_args.size >= 2) ? recv_type.type_args.get(1) : RbType.dyn();
            ctx.stop(v_t);
            return;
          }
        }

                // 2. Class & VAPI inheritance chain property getter / setter lookup
        bool is_setter = call.method_name.has_suffix("=") && call.args.size == 1 &&
                         call.method_name != "==" && call.method_name != "!=" &&
                         call.method_name != "<=" && call.method_name != ">=";

        var prop_name = is_setter
                        ? call.method_name.substring(0, call.method_name.length - 1)
                        : call.method_name;

        var prop = ctx.analyzer.resolve_property(recv_type.class_name, prop_name);
        if (prop == null && !is_setter && call.sane_method_name != prop_name) {
            prop = ctx.analyzer.resolve_property(recv_type.class_name, call.sane_method_name);
            if (prop != null) {
                call.method_name = call.sane_method_name;
            }
        }


        if (prop != null) {
                 if (is_setter) {
         var val_arg = call.args.get(0);
         var enum_val = ctx.analyzer.try_coerce_enum_symbol(val_arg, prop.rb_type);
         if (enum_val != null) {
           call.args.set(0, enum_val);
           call.inferred_type = prop.rb_type;
           ctx.stop(prop.rb_type);
           return;
         }

            if (val_arg.inferred_type.kind != TypeKind.UNKNOWN) {
              prop.rb_type = RbType.unify(prop.rb_type, val_arg.inferred_type);

              // Keep backing field `_prop_name` in sync for `attr_writer`
              if (ctx.analyzer.symtab.classes.has_key(recv_type.class_name)) {
                var csym = ctx.analyzer.symtab.classes[recv_type.class_name];
                var backing = @"_$(prop.name)";

                if (csym.fields.has_key(backing)) {
                  csym.fields[backing].rb_type = RbType.unify(csym.fields[backing].rb_type, prop.rb_type);
                }
              }

              if (ctx.analyzer.needs_cast(val_arg.inferred_type, prop.rb_type)) {
                val_arg.cast_to = prop.rb_type;
              }
            }
          }
          else if (call.args.size == 0) {
            call.is_property_access = true;
          }
          call.inferred_type = prop.rb_type;
          ctx.stop(prop.rb_type);
          return;
        }
        
                // 2b. Fallback: `obj.foo = val` -> `obj.set_foo(val)` & `obj.foo` -> `obj.get_foo()`
        var csym = ctx.analyzer.resolve_class_symbol(recv_type.class_name);
        if (is_setter && call.args.size == 1 && call.method_name != "[]=") {
          var set_name = @"set_$prop_name";
          var set_m = ctx.analyzer.resolve_method(recv_type, call.method_name) ??
                      ctx.analyzer.resolve_method(recv_type, set_name);
          if (set_m != null) {
            call.method_name = set_name;
            call.is_property_access = false;
            RbType? rt = null;
            if (ctx.analyzer.do_resolved(out rt, csym, call, set_m, true, set_name)) {
              ctx.stop(rt);
              return;
            }
          }
        }
        else if (!is_setter && call.args.size == 0 && call.iterator_block == null &&
                 !call.method_name.has_prefix("get_") &&
                 !call.method_name.has_suffix("?") && !call.method_name.has_suffix("!")) {
          // Only fall back to `get_<name>` if `<name>` itself isn't already a method or signal on `recv_type`
          var direct_m = ctx.analyzer.resolve_method(recv_type, call.sane_method_name);
          if (direct_m == null) {
            var get_name = @"get_$(call.sane_method_name)";
            var get_m = ctx.analyzer.resolve_method(recv_type, get_name);
            if (get_m != null && get_m.params.size == 0) {
              call.method_name = get_name;
              call.is_property_access = false;
              RbType? rt = null;
              if (ctx.analyzer.do_resolved(out rt, csym, call, get_m, true, get_name)) {
                ctx.stop(rt);
                return;
              }
            }
          }
        }

      });
    }
  }
}

