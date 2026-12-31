namespace Ruby2Vala.Sema {
  public class StringCallInferer : CallInferer {
    construct {
      description = "Infers types for String methods, slicing, formatting, and Vala string properties";

      infer.connect((ref ctx) => {
        if (ctx.is_stopped) return;

        var call = ctx.call;
        var recv_type = ctx.recv_type;

        // 1. Kernel `sprintf(...)` / `format(...)`
        if (recv_type == null && (call.method_name == "sprintf" || call.method_name == "format") && call.args.size >= 1) {
          call.inferred_type = RbType.string();
          ctx.stop(call.inferred_type);
          return;
        }

        if (recv_type == null || recv_type.kind != TypeKind.STRING) {
          return;
        }

        // 2. Vala `.data` property (`uint8[]`)
        if (call.method_name == "data" && call.args.size == 0) {
          call.is_property_access = true;
          call.inferred_type = RbType.vala_array_of(new RbType(TypeKind.CLASS, "uint8"));
          ctx.stop(call.inferred_type);
          return;
        }

        // 3. String formatting (`fmt % args`) and slicing (`str[i]`, `str[i, len]`, `str[a..b]`)
        if (call.method_name == "%" && call.args.size == 1) {
          call.inferred_type = RbType.string();
          ctx.stop(call.inferred_type);
          return;
        }
        
        if (call.method_name == "*" && call.args.size == 1) {
         call.inferred_type = RbType.string();
         ctx.stop(call.inferred_type);
         return;
       }
       
       if (call.method_name == "<<" && call.args.size == 1) {
         call.inferred_type = RbType.string();
         ctx.stop(call.inferred_type);
         return;
       }



        if (call.method_name == "[]") {
          call.inferred_type = RbType.string();
          ctx.stop(call.inferred_type);
          return;
        }

        // 4. `split` -> `Array<String>`
        if (call.method_name == "split") {
          call.inferred_type = RbType.array_of(RbType.string());
          ctx.stop(call.inferred_type);
          return;
        }

        // 5. `length` / `size` -> `int64` | `index` / `rindex` -> `int64?`
        if ((call.method_name == "length" || call.method_name == "size") && call.args.size == 0) {
          call.inferred_type = RbType.int64();
          ctx.stop(call.inferred_type);
          return;
        }

        if (call.method_name == "index" || call.method_name == "rindex") {
          var idx_t = RbType.int64();
          idx_t.is_nullable = true;
          call.inferred_type = idx_t;
          ctx.stop(call.inferred_type);
          return;
        }

        // 6. String-returning transformations (`upcase`, `downcase`, `strip`, `lstrip`, `rstrip`, `chomp`, `trim`, `gsub`, `sub`, `replace`, `reverse`, `squeeze`, `tr`)
        if (call.method_name == "upcase" || call.method_name == "downcase" ||
            call.method_name == "strip"  || call.method_name == "lstrip" ||
            call.method_name == "rstrip" || call.method_name == "chomp" ||
            call.method_name == "trim"   || call.method_name == "gsub" ||
            call.method_name == "sub"    || call.method_name == "replace" ||
            call.method_name == "reverse" || call.method_name == "capitalize") {
          call.inferred_type = RbType.string();
          ctx.stop(call.inferred_type);
          return;
        }


        // 7. Boolean predicates (`include?`, `start_with?`, `end_with?`, `empty?`, `ascii_only?`)
        if (call.method_name == "include?" || call.method_name == "start_with?" ||
            call.method_name == "end_with?" || call.method_name == "empty?" ||
            call.method_name == "ascii_only?") {
          call.inferred_type = RbType.bool();
          ctx.stop(call.inferred_type);
          return;
        }
      });
    }
  }
}
