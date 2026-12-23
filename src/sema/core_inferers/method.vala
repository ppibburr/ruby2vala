namespace Ruby2Vala.Sema {
  public class MethodAsReceiverCallInferer : CallInferer {
    private RbType? infer_expr(ref CallInferContext ctx, Ir.MethodRefExpr mref, Scope scope) {
      return ctx.analyzer.infer_expr(mref, scope);
    }

    private string? resolve_full_class_name(Ir.ClassDecl? decl) {
      if (decl == null) return null;
      if (decl.namespace_name != null && decl.namespace_name.length > 0) {
        return @"$(decl.namespace_name).$(decl.name)";
      }
      return decl.name;
    }

    construct {
      description = "call inferer for when: Method as call recvr: method(:name).foo";

      infer.connect((ref ctx) => {
        if (ctx.is_stopped) return;

        var symtab = ctx.analyzer.symtab;
        var call = ctx.call;
        var current_class = ctx.analyzer.current_class;
        var analyzer = ctx.analyzer;
        var scope = ctx.scope;

        Ir.MethodRefExpr? mref = null;
        if (call.receiver is Ir.MethodRefExpr) {
          mref = (Ir.MethodRefExpr) call.receiver;
        } else if (call.receiver is Ir.CallExpr) {
          var inner = (Ir.CallExpr) call.receiver;
          if (inner.receiver is Ir.MethodRefExpr && inner.method_name == "[]") {
            mref = (Ir.MethodRefExpr) inner.receiver;
          }
        }
        if (mref == null) return;

        if (mref.resolved_method == null) infer_expr(ref ctx, mref, scope);
        if (mref.resolved_method == null) return;

        Ir.MethodDecl? sig_decl = null;
        string? start_cls = null;
        if (mref.receiver != null && mref.receiver.inferred_type.kind == TypeKind.CLASS) {
          start_cls = mref.receiver.inferred_type.class_name;
        } else if (current_class != null) {
          start_cls = resolve_full_class_name(current_class.decl);
        }

        if (start_cls != null) {
          string? cur = start_cls;
          while (cur != null) {
            if (!symtab.classes.has_key(cur) && current_class != null &&
                current_class.decl.namespace_name != null && current_class.decl.namespace_name.length > 0) {
              var qualified = @"$(current_class.decl.namespace_name).$cur";
              if (symtab.classes.has_key(qualified)) cur = qualified;
            }
            if (!symtab.classes.has_key(cur)) break;

            var csym = symtab.classes[cur];
            if (csym.signals.has_key(mref.method_name)) {
              sig_decl = csym.signals[mref.method_name];
              break;
            }
            if (csym.methods.has_key(mref.method_name) && sig_decl == null) {
              sig_decl = csym.methods[mref.method_name];
            }
            cur = csym.decl.super_class;
          }
        }
        var target_sig = sig_decl ?? mref.resolved_method;

        // Detailed GObject signal indexing: `method(:notify)["uri"]`
        if (call.receiver is Ir.MethodRefExpr && call.method_name == "[]" && call.args.size == 1) {
          call.resolved_method = target_sig;
          call.inferred_type = new RbType(TypeKind.DELEGATE, mref.method_name);
          ctx.stop(call.inferred_type);
          return;
        }


        // 1. `method(:foo).arity`
        if (call.method_name == "arity" && call.args.size == 0) {
          call.inferred_type = RbType.int64();
          ctx.stop(call.inferred_type);
          return;
        }

        // 2b. `method(:use_k).generic_call(Type1, ..., arg1, ...)`
        if (call.method_name == "generic_call") {
          var subs = new Gee.HashMap<string, RbType> ();
          int n_gen = int.min(target_sig.generic_params.size, call.args.size);
          for (int i = 0; i < n_gen; i++) {
            var a = call.args.get(i);
            var raw_t = (a is Ir.VarRefExpr) ? ((Ir.VarRefExpr) a).name : a.inferred_type.to_vala_type();
            subs[target_sig.generic_params.get(i)] = Ruby2Vala.Parser.YardMeta.parse_type(raw_t);
          }

          var ret = target_sig.return_type.copy();
          if (ret.kind == TypeKind.CLASS && ret.class_name != null && subs.has_key(ret.class_name)) {
            var sub_t = subs[ret.class_name].copy();
            sub_t.is_nullable = ret.is_nullable;
            ret = sub_t;
          }
          call.inferred_type = ret;
          ctx.stop(call.inferred_type);
          return;
        }


        // 2. `method(:foo).call(...)`
        if (call.method_name == "call") {
          call.inferred_type = target_sig.return_type.copy();
          ctx.stop(call.inferred_type);
          return;
        }

        // 3. `method(:sig).connect { |...| ... }` (trailing LambdaExpr)
        if (call.args.size > 0 && call.args.get(call.args.size - 1) is Ir.LambdaExpr) {
          var lam = (Ir.LambdaExpr) call.args.get(call.args.size - 1);
          var sig_params = target_sig.params;

          if (lam.params.size == sig_params.size + 1) {
            RbType sender_t;
            if (mref.receiver != null && mref.receiver.inferred_type.kind == TypeKind.CLASS) {
              sender_t = mref.receiver.inferred_type;
            } else if (mref.receiver == null && current_class != null) {
              sender_t = new RbType(TypeKind.CLASS, resolve_full_class_name(current_class.decl));
            } else if (target_sig.declaring_class != null) {
              sender_t = new RbType(TypeKind.CLASS, target_sig.declaring_class);
            } else {
              sender_t = RbType.dyn();
            }

            var p0 = lam.params.get(0);
            p0.rb_type = sender_t;

            var decl_cls = target_sig.declaring_class;
            if (decl_cls != null && sender_t.kind == TypeKind.CLASS && sender_t.class_name != decl_cls) {
              p0.expected_vala_type = decl_cls;
            }

            for (int i = 0; i < sig_params.size; i++) {
              var lp = lam.params.get(i + 1);
              lp.rb_type = sig_params.get(i).rb_type.copy();
              lp.direction = sig_params.get (i).direction;

            }
          } else if (lam.params.size == sig_params.size) {
            for (int i = 0; i < sig_params.size; i++) {
              var lp = lam.params.get(i + 1);
              lp.rb_type = sig_params.get(i).rb_type.copy();
              lp.direction = sig_params.get (i).direction;
            }
          }

          var outer = (lam.captured_scope as Scope) ?? scope;
          if (target_sig.return_type.kind == TypeKind.VOID) {
  lam.inferred_type = new RbType(TypeKind.VOID);
}

          analyzer.analyze_lambda_body(lam, outer);
        }
      });
    }
  }
}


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

          lam.body = call.iterator_block;
          lam.inferred_type = RbType.unknown();
          call.args.add(lam);
          call.iterator_block = null;
        }

        // NO CTX.STOP!

        return;
      });
    }
  }
}
