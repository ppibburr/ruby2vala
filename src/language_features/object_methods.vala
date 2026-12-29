namespace Ruby2Vala {
  namespace Sema {
    public class ObjectMethodsCallInferer : CallInferer {
      construct {
        description = "Infers #nil?, #is_a?, #kind_of?, #inspect, #tap, and #then / #yield_self";

        infer.connect((ref ctx) => {
          if (ctx.is_stopped || ctx.call.receiver == null) return;

          var call = ctx.call;
          var recv_t = ctx.recv_type;
          var mname = call.method_name;

          // 1. `x.nil?` -> bool
          if (mname == "nil?" && call.args.size == 0) {
            ctx.stop(RbType.bool());
            return;
          }

          // 2. `x.is_a?(T)` / `x.kind_of?(T)` -> bool
          if ((mname == "is_a?" || mname == "kind_of?") && call.args.size == 1) {
            ctx.stop(RbType.bool());
            return;
          }

          // 3. `x.inspect` -> string
          if (mname == "inspect" && call.args.size == 0) {
            ctx.stop(RbType.string());
            return;
          }

          // 4. `x.tap { |v| ... }` -> returns receiver type `T`
          if (mname == "tap" && call.args.size == 0 && call.iterator_block != null && recv_t != null) {
            var bscope = new Scope(ctx.scope);
            if (call.block_params.size > 0) {
              bscope.define_or_unify(call.block_params.get(0), recv_t.copy());
            }
            ctx.analyzer.analyze_block(call.iterator_block, bscope, false);
            ctx.stop(recv_t.copy());
            return;
          }

          // 5. `x.then { |v| ... }` / `x.yield_self { |v| ... }` -> returns block's evaluated type
          if ((mname == "then" || mname == "yield_self") && call.args.size == 0 && call.iterator_block != null && recv_t != null) {
            var bscope = new Scope(ctx.scope);
            if (call.block_params.size > 0) {
              bscope.define_or_unify(call.block_params.get(0), recv_t.copy());
            }
            ctx.analyzer.analyze_block(call.iterator_block, bscope, true);
            var ret_t = call.iterator_block.evaluated_type.kind != TypeKind.UNKNOWN
                        ? call.iterator_block.evaluated_type.copy()
                        : RbType.dyn();
            ctx.stop(ret_t);
            return;
          }
        });
      }
    }
  }

  namespace Codegen {
    public class ObjectMethodsCallEmitter : ValaEmitter.CallEmitter {
      construct {
        description = "Emits zero-overhead Vala for #nil?, #is_a?, #kind_of?, #inspect, #tap, and #then";

        receiver.connect((ref ctx) => {
          if (ctx.is_stopped || ctx.call.receiver == null) return ctx.emitted;

          var call = ctx.call;
          var rcode = ctx.rcode;
          var rkind = ctx.rkind;
          var recv_t = call.receiver.inferred_type;
          var mname = call.method_name;
          var emitter = ctx.emitter;

          // 1. `x.nil?`
          if (mname == "nil?" && call.args.size == 0) {
            if (rkind == TypeKind.NIL) return ctx.stop("true");
            if (rkind == TypeKind.DYNAMIC) return ctx.stop(@"($rcode == null || $rcode.is_nil ())");
            if (!recv_t.is_nullable && (rkind == TypeKind.INT || rkind == TypeKind.FLOAT || rkind == TypeKind.BOOL || rkind == TypeKind.RANGE)) {
              return ctx.stop("false");
            }
            return ctx.stop(@"($rcode == null)");
          }

          // 2. `x.is_a?(T)` / `x.kind_of?(T)`
          if ((mname == "is_a?" || mname == "kind_of?") && call.args.size == 1) {
            var arg0 = call.args.get(0);
            string? target_name = null;
            if (arg0 is Ir.VarRefExpr) {
              target_name = ((Ir.VarRefExpr) arg0).name;
            } else if (arg0 is Ir.LiteralExpr) {
              target_name = ((Ir.LiteralExpr) arg0).raw_value.replace("\"", "");
            }

            if (target_name != null) {
              if (target_name == "BasicObject") {
                return ctx.stop("true");
              }
              if (target_name == "Object") {
                bool is_basic_only = (rkind == TypeKind.CLASS && recv_t.class_name == "Ruby.BasicObject");
                return ctx.stop(is_basic_only ? "false" : "true");
              }
              if (target_name == "Integer" || target_name == "Int" || target_name == "Numeric") {
                if (rkind == TypeKind.INT) return ctx.stop("true");
                if (rkind == TypeKind.DYNAMIC) return ctx.stop(@"($rcode != null && $rcode.is_int ())");
                return ctx.stop("false");
              }
              if (target_name == "Float") {
                if (rkind == TypeKind.FLOAT) return ctx.stop("true");
                if (rkind == TypeKind.DYNAMIC) return ctx.stop(@"($rcode != null && $rcode.is_float ())");
                return ctx.stop("false");
              }
              if (target_name == "String") {
                if (rkind == TypeKind.STRING) return ctx.stop("true");
                if (rkind == TypeKind.DYNAMIC) return ctx.stop(@"($rcode != null && $rcode.is_string ())");
                return ctx.stop("false");
              }
              if (target_name == "TrueClass" || target_name == "FalseClass") {
                if (rkind == TypeKind.BOOL) {
                  return ctx.stop(target_name == "TrueClass" ? rcode : @"(!$rcode)");
                }
                if (rkind == TypeKind.DYNAMIC) {
                  return ctx.stop(target_name == "TrueClass"
                                  ? @"($rcode != null && $rcode.is_bool () && $rcode.to_b ())"
                                  : @"($rcode != null && $rcode.is_bool () && !$rcode.to_b ())");
                }
                return ctx.stop("false");
              }
              if (target_name == "Array") {
                if (rkind == TypeKind.ARRAY || rkind == TypeKind.VALA_ARRAY) return ctx.stop("true");
                return ctx.stop("false");
              }
              if (target_name == "Hash") {
                if (rkind == TypeKind.HASH) return ctx.stop("true");
                return ctx.stop("false");
              }
              if (target_name == "NilClass") {
                if (rkind == TypeKind.NIL) return ctx.stop("true");
                if (rkind == TypeKind.DYNAMIC) return ctx.stop(@"($rcode == null || $rcode.is_nil ())");
                if (recv_t.is_nullable) return ctx.stop(@"($rcode == null)");
                return ctx.stop("false");
              }

              // User or external Vala class / interface check
              var cur_ns = ctx.iface != null ? ctx.iface.namespace_name : null;
              var resolved_t = resolve_cast_target_type(arg0, emitter.symtab, cur_ns);
              var target_cls = (resolved_t != null && resolved_t.class_name != null)
                               ? resolved_t.class_name
                               : emitter.qualify_class_name(target_name);

              if (rkind == TypeKind.CLASS && recv_t.class_name == target_cls) {
                return ctx.stop(recv_t.is_nullable ? @"($rcode != null)" : "true");
              }
              if (rkind == TypeKind.DYNAMIC) {
                bool is_inst = (resolved_t != null && emitter.is_fundamental_instance(resolved_t));
                return ctx.stop(is_inst
                                ? @"($rcode != null && $rcode.as_instance () is $target_cls)"
                                : @"($rcode != null && $rcode.as_object () is $target_cls)");
              }

              return ctx.stop(@"($rcode is $target_cls)");
            }
          }

          // 3. `x.inspect`
          if (mname == "inspect" && call.args.size == 0) {
            if (rkind == TypeKind.NIL) return ctx.stop("\"nil\"");
            if (rkind == TypeKind.STRING) {
              return ctx.stop(recv_t.is_nullable
                              ? @"($rcode != null ? @\"\\\"$$(($rcode).escape ())\\\"\" : \"nil\")"
                              : @"@\"\\\"$$(($rcode).escape ())\\\"\"");
            }
            if (rkind == TypeKind.INT || rkind == TypeKind.FLOAT || rkind == TypeKind.BOOL) {
              return ctx.stop(@"($rcode).to_string ()");
            }
            if (rkind == TypeKind.DYNAMIC) {
              return ctx.stop(@"($rcode != null ? ($rcode.is_string () ? @\"\\\"$$(($rcode.to_s ()).escape ())\\\"\" : $rcode.to_s ()) : \"nil\")");
            }
            return ctx.stop(@"($rcode != null ? ($rcode).to_string () : \"nil\")");
          }


          // 4. `x.tap { |v| ... }` -> `RubyRuntime.tap<T> (x, (v) => { ... })`
          if (mname == "tap" && call.args.size == 0 && call.iterator_block != null) {
            var t_arg = recv_t.to_generic_arg();
            string param_str = call.block_params.size > 0
                               ? escape_vala_ident(call.block_params.get(0))
                               : "_it";
            var body_str = emitter.render_closure_body(param_str, call.iterator_block, null, new RbType(TypeKind.VOID), null);
            return ctx.stop(@"RubyRuntime.tap<$t_arg> ($rcode, $body_str)");
          }

          // 5. `x.then { |v| ... }` / `x.yield_self { |v| ... }` -> `RubyRuntime.yield_self<T, R> (x, (v) => { ... })`
          if ((mname == "then" || mname == "yield_self") && call.args.size == 0 && call.iterator_block != null) {
            var t_arg = recv_t.to_generic_arg();
            var ret_t = call.inferred_type;
            var r_arg = ret_t.to_generic_arg();
            string param_str = call.block_params.size > 0
                               ? escape_vala_ident(call.block_params.get(0))
                               : "_it";

            var stmts = call.iterator_block.statements;
            if (stmts.size == 0) {
              return ctx.stop("null");
            }

            var last = stmts.get(stmts.size - 1);
            bool has_tail_expr = (last is Ir.ExprStmt);
            if (has_tail_expr) {
              ((Ir.ExprStmt) last).is_implicit_return = true;
            }
            var body_str = emitter.render_closure_body(param_str, call.iterator_block, null, ret_t, has_tail_expr ? null : "return null;");
            return ctx.stop(@"RubyRuntime.yield_self<$t_arg, $r_arg> ($rcode, $body_str)");
          }



          return ctx.emitted;
        });
      }
    }
  }

  public class ObjectMethodsLanguageFeature : LanguageFeature {
    construct {
      description = "Compile-time Ruby object methods (#nil?, #is_a?, #kind_of?, #inspect, #tap, #then)";
      call_inferer = new Sema.ObjectMethodsCallInferer();
      call_emitter = new Codegen.ObjectMethodsCallEmitter();
    }
  }
}
