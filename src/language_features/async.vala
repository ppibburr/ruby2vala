namespace Ruby2Vala {
  public class AsyncLanguageFeature : Ruby2Vala.LanguageFeature {
    internal static int generator_depth = 0;
    internal static RbType? inferred_generator_elem_type = null;
    internal static string? active_generator_var = null;

    construct {
      description = "Native Vala `async` methods (`# @async`), `defer` (`yield`), `.begin` / `.end` / `.callback`, `await`, and `RubyRuntime.Generator<G>`";
      new Sema.AsyncCallInferer ();
      new Codegen.AsyncCallEmitter ();
    }

    public override RbType? infer_expr (Sema.TypeAnalyzer analyzer, Ir.Expr expr, Sema.Scope scope) {
      if (expr is Ir.DeferExpr) {
        var def = (Ir.DeferExpr) expr;

        // Inside `Generator.new { ... }`, `defer(val)` infers `G` instead of marking enclosing method `async`
        if (generator_depth > 0) {
          if (def.target != null) {
            var tt = analyzer.infer_expr(def.target, scope);
            inferred_generator_elem_type = (inferred_generator_elem_type == null)
                                           ? tt.copy()
                                           : RbType.unify(inferred_generator_elem_type, tt);
            def.inferred_type = tt;
            return tt;
          }
          def.inferred_type = new RbType(TypeKind.VOID);
          return def.inferred_type;
        }

        if (analyzer.current_method != null && !analyzer.current_method.is_async) {
          analyzer.current_method.is_async = true;
        }

        if (def.target != null) {
          var tt = analyzer.infer_expr(def.target, scope);
          def.inferred_type = tt;
          return tt;
        }

        def.inferred_type = new RbType(TypeKind.VOID);
        return def.inferred_type;
      }

      if (expr is Ir.AwaitExpr) {
        var aw = (Ir.AwaitExpr) expr;
        if (aw.target is Ir.CallExpr) {
          var call = (Ir.CallExpr) aw.target;

          // Case A: `await method(:async1).call(args...)` or `await method(:async1).begin(args...)`
          if (call.receiver is Ir.MethodRefExpr &&
              (call.method_name == "call" || call.method_name == "begin")) {
            var mref = (Ir.MethodRefExpr) call.receiver;
            if (mref.resolved_method == null) analyzer.infer_expr(mref, scope);
            var target_m = mref.resolved_method;
            if (target_m != null) {
              foreach (var a in call.args) {
                analyzer.infer_expr(a, scope);
              }
              analyzer.propagate_call_args_list(call.args, target_m);
              aw.inferred_type = target_m.return_type.copy();
              return aw.inferred_type;
            }
          }

          // Case B: `await file.load_contents_async(args...)` or `await async_fn(args...)`
          var rt = analyzer.infer_expr(call, scope);
          aw.inferred_type = (call.resolved_method != null)
                             ? call.resolved_method.return_type.copy()
                             : rt.copy();
          return aw.inferred_type;
        }

        aw.inferred_type = analyzer.infer_expr(aw.target, scope);
        return aw.inferred_type;
      }

      return null;
    }

    public override string? emit_expr_unwrapped (Codegen.ValaEmitter emitter, Ir.Expr expr) {
      if (!(expr is Ir.DeferExpr)) return null;

      var def = (Ir.DeferExpr) expr;

      // Inside `Generator.new { ... }`: `defer(val)` -> `yield _gen_0.defer_value (val)`
      if (active_generator_var != null) {
        string val_code = (def.target != null) ? emitter.emit_expr(def.target) : "null";
        return @"yield $active_generator_var.defer_value ($val_code)";
      }

      if (def.target != null) {
        return @"yield $(emitter.emit_expr_unwrapped (def.target))";
      }
      return "yield";
    }
  }
}

namespace Ruby2Vala.Sema {
  public class AsyncCallInferer : CallInferer {
    construct {
      description = "Infers `.begin`, `.end`, and `.callback` on async MethodRefExpr targets and `Generator.new` / `g.resume`";

      infer.connect((ref ctx) => {
        if (ctx.is_stopped && !is_enumerable_object(ctx.recv_type)) return;


        var call = ctx.call;
        var analyzer = ctx.analyzer;
        var recv_type = ctx.recv_type;


        // 1. `Generator.new { ... }` (note: LastArgLambdaInjectionCallInferer moves trailing block into `call.args[0]` as LambdaExpr)
        if (call.receiver is Ir.VarRefExpr && ((Ir.VarRefExpr) call.receiver).name == "Generator" &&
            call.method_name == "new") {
          Ir.Block? gen_blk = call.iterator_block;
          if (gen_blk == null && call.args.size == 1 && call.args.get(0) is Ir.LambdaExpr) {
            gen_blk = ((Ir.LambdaExpr) call.args.get(0)).body;
          }

          if (gen_blk != null) {
            var prev_elem = AsyncLanguageFeature.inferred_generator_elem_type;
            AsyncLanguageFeature.inferred_generator_elem_type = null;
            AsyncLanguageFeature.generator_depth++;

            analyzer.analyze_block(gen_blk, new Scope(ctx.scope), false);

            AsyncLanguageFeature.generator_depth--;
            var elem_t = AsyncLanguageFeature.inferred_generator_elem_type ?? RbType.dyn();
            AsyncLanguageFeature.inferred_generator_elem_type = prev_elem;

            var gen_arg = elem_t.to_generic_arg();
            var gen_t = new RbType(TypeKind.CLASS, @"RubyRuntime.Generator<$gen_arg>");
            gen_t.type_args.add(elem_t);
            call.inferred_type = gen_t;
            ctx.stop(gen_t);
            return;
          }
        }


        // 2. `g.resume` / `g.next` on `RubyRuntime.Generator<G>`
        if (recv_type != null && recv_type.kind == TypeKind.CLASS && recv_type.class_name != null &&
            recv_type.class_name.has_prefix("RubyRuntime.Generator<") && call.method_name == "resume" &&
            call.args.size == 0) {
          call.can_throw = true;
          if (analyzer.rescue_depth == 0 && analyzer.current_method != null) {
            analyzer.current_method.can_throw = true;
          }
          var elem_t = (recv_type.type_args.size > 0) ? recv_type.type_args.get(0).as_nullable() : RbType.dyn();
          call.inferred_type = elem_t;
          ctx.stop(elem_t);
          return;
        }
        
        // 2b. `Enumerable` / `Enumerator` / `Generator` methods with blocks (`each`, `map`, `select`, `reject`, `find`, `any?`, `all?`, `count`, `reduce`)
        bool has_trailing_lam = (call.args.size >= 1 && call.args.get(call.args.size - 1) is Ir.LambdaExpr);
        if (is_enumerable_object(recv_type) && (call.iterator_block != null || has_trailing_lam)) {
          var elem_t = (recv_type.type_args.size > 0) ? recv_type.type_args.get(0).copy() : RbType.dyn();
          Ir.LambdaExpr lam;

          if (call.iterator_block != null) {
            var bscope = new Scope(ctx.scope);
            if (call.method_name == "reduce" || call.method_name == "inject") {
              var acc_t = (call.args.size > 0) ? call.args.get(0).inferred_type.copy() : elem_t;
              if (call.block_params.size > 0) bscope.define_or_unify(call.block_params.get(0), acc_t);
              if (call.block_params.size > 1) bscope.define_or_unify(call.block_params.get(1), elem_t);
            } else if (call.block_params.size > 0) {
              bscope.define_or_unify(call.block_params.get(0), elem_t);
            }

            bool is_void_blk = (call.method_name == "each");
            analyzer.analyze_block(call.iterator_block, bscope, !is_void_blk);

            lam = new Ir.LambdaExpr();
            lam.body = call.iterator_block;
            lam.captured_scope = ctx.scope;
            for (int pi = 0; pi < call.block_params.size; pi++) {
              var pd = new Ir.ParamDecl();
              pd.name = call.block_params.get(pi);
              pd.rb_type = (call.method_name == "reduce" && pi == 0 && call.args.size > 0)
                           ? call.args.get(0).inferred_type.copy()
                           : elem_t;
              lam.params.add(pd);
            }
            if (is_void_blk) {
              lam.return_type = new RbType(TypeKind.VOID);
              lam.inferred_type = new RbType(TypeKind.VOID);
            } else {
              lam.return_type = call.iterator_block.evaluated_type.copy();
              lam.inferred_type = new RbType(TypeKind.DELEGATE, "Lambda");
            }
            if (!is_void_blk && lam.body.statements.size > 0 && lam.body.statements.get(lam.body.statements.size - 1) is Ir.ExprStmt) {
              ((Ir.ExprStmt) lam.body.statements.get(lam.body.statements.size - 1)).is_implicit_return = true;
            }
            call.iterator_block = null;
            call.args.add(lam);
          } else {
            lam = (Ir.LambdaExpr) call.args.get(call.args.size - 1);
          }

          if (call.method_name == "any?") call.method_name = "any";
          if (call.method_name == "all?") call.method_name = "all";

          if (call.method_name == "each") {
            call.inferred_type = new RbType(TypeKind.VOID);
          } else if (call.method_name == "map" || call.method_name == "collect") {
            call.inferred_type = RbType.array_of(lam.return_type.kind != TypeKind.UNKNOWN ? lam.return_type : RbType.dyn());
          } else if (call.method_name == "select" || call.method_name == "find_all" || call.method_name == "filter" || call.method_name == "reject") {
            call.inferred_type = RbType.array_of(elem_t);
          } else if (call.method_name == "find" || call.method_name == "detect") {
            call.inferred_type = elem_t.as_nullable();
          } else if (call.method_name == "any" || call.method_name == "all") {
            call.inferred_type = RbType.bool();
          } else if (call.method_name == "count") {
            call.inferred_type = RbType.int64();
          } else if (call.method_name == "reduce" || call.method_name == "inject") {
            call.inferred_type = (call.args.size > 1) ? call.args.get(0).inferred_type.copy() : elem_t;
          } else {
            call.inferred_type = RbType.dyn();
          }
          ctx.inferred = call.inferred_type;
          ctx.stop(call.inferred_type);
          return;
        }


        // 2c. 0-arg `Enumerable` / `Enumerator` / `Generator` methods (`to_a`, `count`, `any?`, `all?`)
        if (is_enumerable_object(recv_type) && call.iterator_block == null && call.args.size == 0) {
          var elem_t = (recv_type.type_args.size > 0) ? recv_type.type_args.get(0).copy() : RbType.dyn();

          if (call.method_name == "to_a") {
            call.can_throw = true;
            if (analyzer.rescue_depth == 0 && analyzer.current_method != null) {
              analyzer.current_method.can_throw = true;
            }
            call.inferred_type = RbType.array_of(elem_t);
            ctx.inferred = call.inferred_type;
            ctx.stop(call.inferred_type);
            return;
          }

          if (call.method_name == "count") {
            call.can_throw = true;
            if (analyzer.rescue_depth == 0 && analyzer.current_method != null) {
              analyzer.current_method.can_throw = true;
            }
            call.inferred_type = RbType.int64();
            ctx.inferred = call.inferred_type;
            ctx.stop(call.inferred_type);
            return;
          }

          if (call.method_name == "any?" || call.method_name == "any" ||
              call.method_name == "all?" || call.method_name == "all") {
            if (call.method_name == "any?") call.method_name = "any";
            if (call.method_name == "all?") call.method_name = "all";
            call.can_throw = true;
            if (analyzer.rescue_depth == 0 && analyzer.current_method != null) {
              analyzer.current_method.can_throw = true;
            }
            call.inferred_type = RbType.bool();
            ctx.inferred = call.inferred_type;
            ctx.stop(call.inferred_type);
            return;
          }
        }


        // 3. `.callback`, `.begin`, `.end` on async `MethodRefExpr`
        if (!(call.receiver is Ir.MethodRefExpr)) return;

        var mref = (Ir.MethodRefExpr) call.receiver;
        if (mref.resolved_method == null) analyzer.infer_expr(mref, ctx.scope);
        var target_m = mref.resolved_method;
        if (target_m == null || !target_m.is_async) return;

        if (call.method_name == "callback" && call.args.size == 0) {
          call.is_property_access = true;
          call.inferred_type = new RbType(TypeKind.DELEGATE, "GLib.SourceFunc");
          ctx.stop(call.inferred_type);
          return;
        }

        if (call.method_name == "begin") {
          analyzer.propagate_call_args_list(call.args, target_m);
          call.inferred_type = new RbType(TypeKind.VOID);
          ctx.stop(call.inferred_type);
          return;
        }

        if (call.method_name == "end") {
          if (target_m.can_throw) {
            call.can_throw = true;
            if (analyzer.rescue_depth == 0 && analyzer.current_method != null) {
              analyzer.current_method.can_throw = true;
            }
          }
          call.inferred_type = target_m.return_type.copy();
          ctx.stop(call.inferred_type);
          return;
        }
      });
    }
  }
}

namespace Ruby2Vala.Codegen {
  public class AsyncCallEmitter : ValaEmitter.CallEmitter {
    construct {
      description = "Emits `.begin`, `.end`, `.callback` on async MethodRefExpr targets and `Generator.new`";

      receiver.connect((ref ctx) => {
        if (ctx.is_stopped) return null;

        var call = ctx.call;
        var emitter = ctx.emitter;

        // 1. `Generator.new { ... }` -> `new RubyRuntime.Generator<G> ((_gen_0) => { ... })`
        if (call.receiver is Ir.VarRefExpr && ((Ir.VarRefExpr) call.receiver).name == "Generator" &&
            call.method_name == "new") {
          Ir.Block? gen_blk = call.iterator_block;
          if (gen_blk == null && call.args.size == 1 && call.args.get(0) is Ir.LambdaExpr) {
            gen_blk = ((Ir.LambdaExpr) call.args.get(0)).body;
          }

          if (gen_blk != null) {
            var helper_name = @"_r2v_gen_$(emitter.temp_counter++)";
            var gen_var = @"_gen_$(emitter.temp_counter++)";
            var vtype = call.inferred_type.to_vala_type();

            var prev_gen = AsyncLanguageFeature.active_generator_var;
            AsyncLanguageFeature.active_generator_var = gen_var;

            // Render block statements into a standalone `public static async void` helper
            var body_str = emitter.render_async_helper_body(helper_name, @"$vtype $gen_var", gen_blk, gen_var);

            // stderr.printf("gen_body_part: present.\n");

            AsyncLanguageFeature.active_generator_var = prev_gen;
            emitter.extra_top_level_defs.add(body_str);
            return ctx.stop(@"new $vtype ((_g) => { $helper_name.begin (_g); })");


          }
        }


        // 2. `.callback`, `.begin`, `.end` on async `MethodRefExpr`
        if (!(call.receiver is Ir.MethodRefExpr)) return null;

        var mref = (Ir.MethodRefExpr) call.receiver;
        if (mref.resolved_method == null || !mref.resolved_method.is_async) return null;

        if (call.method_name == "callback" && call.args.size == 0) {
          return ctx.stop(@"$(ctx.rcode).callback");
        }
        if (call.method_name == "begin") {
          return ctx.stop(@"$(ctx.rcode).begin ($(emitter.emit_call_arg_list (call)))");
        }
        if (call.method_name == "end") {
          return ctx.stop(@"$(ctx.rcode).end ($(emitter.emit_call_arg_list (call)))");
        }
        return null;
      });
    }
    
    
  }
}
