namespace Ruby2Vala {
  public class MethodLanguageFeature : LanguageFeature {
    construct {
      description = "Method references (`method(:fn)`, `method(:super)`, `superclass.instance_method(:fn)`), first-class delegate variables, `.call` / `.arity` / `.generic_call`, and signal `.connect`";
      new Sema.MethodCallInferer ();
      new Codegen.MethodCallEmitter ();
    }

    private static string? resolve_full_class_name (Ir.ClassDecl? decl) {
      if (decl == null) return null;
      if (decl.namespace_name != null && decl.namespace_name.length > 0) {
        return @"$(decl.namespace_name).$(decl.name)";
      }
      return decl.name;
    }

    internal static Ir.MethodDecl? find_super_method (Sema.SymbolTable symtab, Ir.ClassDecl? current_decl, string method_name) {
      if (current_decl == null) return null;
      string? cur = current_decl.super_class;
      int depth = 0;
      while (cur != null && depth < 32) {
        if (!symtab.classes.has_key(cur) && current_decl.namespace_name != null && current_decl.namespace_name.length > 0) {
          var qualified = @"$(current_decl.namespace_name).$cur";
          if (symtab.classes.has_key(qualified)) cur = qualified;
        }
        if (!symtab.classes.has_key(cur)) break;

        var csym = symtab.classes[cur];
        if (csym.methods.has_key(method_name)) {
          return csym.methods[method_name];
        }
        cur = csym.decl.super_class;
        depth++;
      }
      return null;
    }

    internal static string emit_super_forwarding_closure (Ir.MethodDecl? target_m, string fallback_name) {
      string mname = Sema.sanitize_rb_ident(target_m != null ? (target_m.emit_name ?? target_m.name) : fallback_name);
      if (target_m == null) {
        return @"() => { base.$mname (); }";
      }
      var p_headers = new Gee.ArrayList<string> ();
      var p_args = new Gee.ArrayList<string> ();
      for (int i = 0; i < target_m.params.size; i++) {
        var p = target_m.params.get(i);
        string dir = (p.direction == Ir.ParamDirection.REF) ? "ref "
                   : (p.direction == Ir.ParamDirection.OUT) ? "out "
                   : "";
        string pname = @"_sa$i";
        p_headers.add(@"$dir$pname");
        p_args.add(@"$dir$pname");
      }
      bool is_void = (target_m.return_type == null || target_m.return_type.kind == TypeKind.VOID);
      string ret_kw = is_void ? "" : "return ";
      return @"($(string.joinv (", ", p_headers.to_array ()))) => { $(ret_kw)base.$mname ($(string.joinv (", ", p_args.to_array ()))); }";
    }

    public override RbType? infer_expr (Sema.TypeAnalyzer analyzer, Ir.Expr expr, Sema.Scope scope) {
      if (!(expr is Ir.MethodRefExpr)) return null;

      var mref = (Ir.MethodRefExpr) expr;
      RbType? recv_t = null;

      // Support `method(:super)` inside an overriding instance method
      if (mref.receiver == null && mref.method_name == "super" && analyzer.current_class != null && analyzer.current_method != null) {
        mref.is_super = true;
        mref.method_name = analyzer.current_method.name;
        mref.resolved_method = find_super_method(analyzer.symtab, analyzer.current_class.decl, mref.method_name);
      }

      if (!mref.is_super) {
        if (mref.receiver != null) {
          recv_t = analyzer.infer_expr(mref.receiver, scope);

          if (mref.receiver is Ir.VarRefExpr) {
            var cname = ((Ir.VarRefExpr) mref.receiver).name;
            if (analyzer.symtab.classes.has_key(cname) &&
                analyzer.symtab.classes[cname].methods.has_key(mref.method_name)) {
              mref.resolved_method = analyzer.symtab.classes[cname].methods[mref.method_name];
            }
          }
        } else if (analyzer.current_class != null) {
          recv_t = new RbType(TypeKind.CLASS, resolve_full_class_name(analyzer.current_class.decl));
        }

        if (mref.resolved_method == null) {
          mref.resolved_method = analyzer.resolve_method(recv_t, mref.method_name);
        }

        // Also check GObject signals on the receiver class hierarchy
        if (mref.resolved_method == null && recv_t != null && recv_t.class_name != null) {
          string? cur = recv_t.class_name;
          while (cur != null) {
            if (!analyzer.symtab.classes.has_key(cur) && analyzer.current_class != null &&
                analyzer.current_class.decl.namespace_name != null &&
                analyzer.current_class.decl.namespace_name.length > 0) {
              var qualified = @"$(analyzer.current_class.decl.namespace_name).$cur";
              if (analyzer.symtab.classes.has_key(qualified)) cur = qualified;
            }
            if (!analyzer.symtab.classes.has_key(cur)) break;

            var csym = analyzer.symtab.classes[cur];
            if (csym.signals.has_key(mref.method_name)) {
              mref.resolved_method = csym.signals[mref.method_name];
              break;
            }
            cur = csym.decl.super_class;
          }
        }
      }

      // Synthesize or reuse canonical delegate for first-class `m = method(:fn)` assignment
      if (mref.resolved_method != null && !mref.resolved_method.is_signal &&
          mref.resolved_method.generic_params.size == 0) {

        var target_m = mref.resolved_method;
        var ptypes = new Gee.ArrayList<RbType> ();
        foreach (var p in target_m.params) {
          ptypes.add(analyzer.qualify_rb_type(p.rb_type));
        }
        var ret_t = analyzer.qualify_rb_type(target_m.return_type.kind != TypeKind.UNKNOWN
                                             ? target_m.return_type
                                             : new RbType(TypeKind.VOID));
        var del_name = analyzer.canonical_block_delegate_name(ptypes, ret_t);

        if (!analyzer.symtab.delegates.has_key(del_name) && analyzer.current_program != null) {
          var del_decl = new Ir.MethodDecl();
          del_decl.name = del_name;
          del_decl.is_delegate = true;
          del_decl.delegate_type_name = del_name;
          del_decl.return_explicit = true;
          del_decl.return_type = ret_t;
          del_decl.can_throw = target_m.can_throw;

          for (int i = 0; i < ptypes.size; i++) {
            var dp = new Ir.ParamDecl();
            dp.name = @"a$i";
            dp.rb_type = ptypes.get(i);
            dp.is_explicit = true;
            del_decl.params.add(dp);
          }

          analyzer.symtab.delegates[del_name] = del_decl;
          analyzer.current_program.top_level_methods.add(del_decl);
        }

        mref.inferred_type = new RbType(TypeKind.DELEGATE, del_name);
        return mref.inferred_type;
      }

      mref.inferred_type = new RbType(TypeKind.DELEGATE, mref.method_name);
      return mref.inferred_type;
    }

    public override string? emit_expr_unwrapped (Codegen.ValaEmitter emitter, Ir.Expr expr) {
      if (!(expr is Ir.MethodRefExpr)) return null;

      var mref = (Ir.MethodRefExpr) expr;
      if (mref.is_super) {
        return emit_super_forwarding_closure(mref.resolved_method, mref.method_name ?? "");
      }
      if (mref.receiver != null) {
        return @"$(emitter.emit_expr (mref.receiver)).$(mref.method_name)";
      }
      if (emitter.current_class != null) {
        if (emitter.current_method != null && emitter.current_method.is_static) {
          return @"$(emitter.current_class.name).$(mref.method_name)";
        }
        return @"this.$(mref.method_name)";
      }
      return mref.method_name;
    }
  }
}

namespace Ruby2Vala.Sema {
  public class MethodCallInferer : CallInferer {
    private static string? resolve_full_class_name (Ir.ClassDecl? decl) {
      if (decl == null) return null;
      if (decl.namespace_name != null && decl.namespace_name.length > 0) {
        return @"$(decl.namespace_name).$(decl.name)";
      }
      return decl.name;
    }

    construct {
      description = "Infers .arity, .call, .generic_call, superclass.instance_method(:fn), signal indexing [], and .connect on MethodRefExpr and Delegate types";

      infer.connect((ref ctx) => {
        if (ctx.is_stopped) return;

        var symtab = ctx.analyzer.symtab;
        var call = ctx.call;
        var current_class = ctx.analyzer.current_class;
        var analyzer = ctx.analyzer;
        var scope = ctx.scope;
        var recv_type = ctx.recv_type;

             // 0. `superclass.instance_method(:name)` inside a subclass instance method
     bool is_superclass_recv = (call.receiver is Ir.VarRefExpr && ((Ir.VarRefExpr) call.receiver).name == "superclass") ||
                               (call.receiver is Ir.CallExpr && ((Ir.CallExpr) call.receiver).receiver == null &&
                                ((Ir.CallExpr) call.receiver).method_name == "superclass" && ((Ir.CallExpr) call.receiver).args.size == 0);
     if (call.method_name == "instance_method" && call.args.size == 1 && current_class != null && is_superclass_recv) {

          var arg0 = call.args.get(0);
          if (arg0 is Ir.LiteralExpr && ((Ir.LiteralExpr) arg0).is_symbol) {
            var sym_name = Sema.sanitize_rb_ident(((Ir.LiteralExpr) arg0).raw_value.replace("\"", ""));
            var target_m = MethodLanguageFeature.find_super_method(symtab, current_class.decl, sym_name);
            call.resolved_method = target_m;
            if (target_m != null) {
              var ptypes = new Gee.ArrayList<RbType> ();
              foreach (var p in target_m.params) {
                ptypes.add(analyzer.qualify_rb_type(p.rb_type));
              }
              var ret_t = analyzer.qualify_rb_type(target_m.return_type.kind != TypeKind.UNKNOWN
                                                   ? target_m.return_type
                                                   : new RbType(TypeKind.VOID));
              var del_name = analyzer.canonical_block_delegate_name(ptypes, ret_t);

              if (!symtab.delegates.has_key(del_name) && analyzer.current_program != null) {
                var del_decl = new Ir.MethodDecl();
                del_decl.name = del_name;
                del_decl.is_delegate = true;
                del_decl.delegate_type_name = del_name;
                del_decl.return_explicit = true;
                del_decl.return_type = ret_t;
                del_decl.can_throw = target_m.can_throw;

                for (int i = 0; i < ptypes.size; i++) {
                  var dp = new Ir.ParamDecl();
                  dp.name = @"a$i";
                  dp.rb_type = ptypes.get(i);
                  dp.is_explicit = true;
                  del_decl.params.add(dp);
                }

                symtab.delegates[del_name] = del_decl;
                analyzer.current_program.top_level_methods.add(del_decl);
              }

              call.inferred_type = new RbType(TypeKind.DELEGATE, del_name);
              ctx.stop(call.inferred_type);
              return;
            }
          }
        }

        // 1. Calls on `Ir.MethodRefExpr` (or `method(:notify)["uri"].connect`)
        Ir.MethodRefExpr? mref = null;
        if (call.receiver is Ir.MethodRefExpr) {
          mref = (Ir.MethodRefExpr) call.receiver;
        } else if (call.receiver is Ir.CallExpr) {
          var inner = (Ir.CallExpr) call.receiver;
          if (inner.receiver is Ir.MethodRefExpr && inner.method_name == "[]") {
            mref = (Ir.MethodRefExpr) inner.receiver;
          }
        }

        if (mref != null) {
          if (mref.resolved_method == null) analyzer.infer_expr(mref, scope);
          if (mref.resolved_method == null) return;

          Ir.MethodDecl? sig_decl = null;
          string? start_cls = null;
          if (mref.receiver != null && mref.receiver.inferred_type.kind == TypeKind.CLASS) {
            start_cls = mref.receiver.inferred_type.class_name;
          } else if (current_class != null) {
            start_cls = resolve_full_class_name(current_class.decl);
          }

          if (!mref.is_super && start_cls != null) {
            string? cur = start_cls;
            while (cur != null) {
              if (!symtab.classes.has_key(cur) && current_class != null &&
                  current_class.decl.namespace_name != null &&
                  current_class.decl.namespace_name.length > 0) {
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

          // `method(:foo).arity`
          if (call.method_name == "arity" && call.args.size == 0) {
            call.inferred_type = RbType.int64();
            ctx.stop(call.inferred_type);
            return;
          }

          // `method(:use_k).generic_call(Type1, ..., arg1, ...)`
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

          // `method(:foo).call(...)`
          if (call.method_name == "call") {
            if (target_sig.can_throw) {
              call.can_throw = true;
              if (analyzer.rescue_depth == 0 && analyzer.current_method != null) {
                analyzer.current_method.can_throw = true;
              }
            }
            analyzer.propagate_call_args_list(call.args, target_sig);
            call.inferred_type = target_sig.return_type.copy();
            ctx.stop(call.inferred_type);
            return;
          }

          // `method(:sig).connect { |...| ... }` (trailing LambdaExpr)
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
                lp.direction = sig_params.get(i).direction;
              }
            } else if (lam.params.size == sig_params.size) {
              for (int i = 0; i < sig_params.size; i++) {
                var lp = lam.params.get(i);
                lp.rb_type = sig_params.get(i).rb_type.copy();
                lp.direction = sig_params.get(i).direction;
              }
            }

            var outer = (lam.captured_scope as Scope) ?? scope;
            if (target_sig.return_type.kind == TypeKind.VOID) {
              lam.inferred_type = new RbType(TypeKind.VOID);
            }

            analyzer.analyze_lambda_body(lam, outer);
          }
          return;
        }

        // 2. Calls on `TypeKind.DELEGATE` or registered delegate class (`block.call(...)`, `m_add.call(...)`, `m_add.arity`)
        bool is_delegate = (recv_type != null &&
                            (recv_type.kind == TypeKind.DELEGATE ||
                             (recv_type.kind == TypeKind.CLASS && recv_type.class_name != null &&
                              symtab.delegates.has_key(recv_type.class_name))));
        if (!is_delegate) return;

        if (call.method_name == "arity" && call.args.size == 0) {
          call.inferred_type = RbType.int64();
          ctx.stop(call.inferred_type);
          return;
        }

        if (call.method_name == "call") {
          if (recv_type.class_name != null && symtab.delegates.has_key(recv_type.class_name)) {
            var del_decl = symtab.delegates[recv_type.class_name];
            if (del_decl.can_throw) {
              call.can_throw = true;
              if (analyzer.rescue_depth == 0 && analyzer.current_method != null) {
                analyzer.current_method.can_throw = true;
              }
            }
            analyzer.refine_block_delegate_from_call(del_decl, call.args, call.is_statement);
            analyzer.propagate_call_args_list(call.args, del_decl);
            call.inferred_type = del_decl.return_type;
            ctx.stop(del_decl.return_type);
            return;
          }
          call.inferred_type = new RbType(TypeKind.VOID);
          ctx.stop(call.inferred_type);
          return;
        }
      });
    }
  }
}

namespace Ruby2Vala.Codegen {
  public class MethodCallEmitter : ValaEmitter.CallEmitter {
    construct {
      description = "Emits .arity, .call, .generic_call, superclass.instance_method(:fn), signal indexing, and .connect on MethodRefExpr and Delegate types";

      receiver.connect((ref ctx) => {
        if (ctx.is_stopped) return null;

        var call = ctx.call;
        var emitter = ctx.emitter;
        var rcode = ctx.rcode;
        var rkind = ctx.rkind;

     // 0. `superclass.instance_method(:name)` -> `(a0, ...) => { return base.name (a0, ...); }`
     bool is_superclass_recv = (call.receiver is Ir.VarRefExpr && ((Ir.VarRefExpr) call.receiver).name == "superclass") ||
                               (call.receiver is Ir.CallExpr && ((Ir.CallExpr) call.receiver).receiver == null &&
                                ((Ir.CallExpr) call.receiver).method_name == "superclass" && ((Ir.CallExpr) call.receiver).args.size == 0);
     if (call.method_name == "instance_method" && call.args.size == 1 && is_superclass_recv) {
       var arg0 = call.args.get(0);
       string fallback = (arg0 is Ir.LiteralExpr) ? ((Ir.LiteralExpr) arg0).raw_value.replace("\"", "") : "super";
       return ctx.stop(MethodLanguageFeature.emit_super_forwarding_closure(call.resolved_method, fallback));
     }


        // 1. Direct calls on `Ir.MethodRefExpr`
        if (call.receiver is Ir.MethodRefExpr) {
          var mref = (Ir.MethodRefExpr) call.receiver;

          // `method(:notify)["uri"]` -> `this.notify["uri"]`
          if (call.method_name == "[]" && call.args.size == 1) {
            return ctx.stop(@"$rcode[$(emitter.emit_expr (call.args.get (0)))]");
          }

          if (call.method_name == "arity" && call.args.size == 0) {
            int arity = (mref.resolved_method != null) ? mref.resolved_method.params.size : 0;
            return ctx.stop(@"$arity");
          }

          if (call.method_name == "call") {
            if (mref.is_super) {
              return ctx.stop(@"($rcode) ($(emitter.emit_call_arg_list (call)))");
            }
            return ctx.stop(@"$rcode ($(emitter.emit_call_arg_list (call)))");
          }

          if (call.method_name == "generic_call") {
            int n_gen = (mref.resolved_method != null) ? mref.resolved_method.generic_params.size : 1;
            var type_parts = new Gee.ArrayList<string> ();
            for (int i = 0; i < n_gen && i < call.args.size; i++) {
              var a = call.args.get(i);
              var raw_t = (a is Ir.VarRefExpr) ? ((Ir.VarRefExpr) a).name : a.inferred_type.to_vala_type();
              type_parts.add(Ruby2Vala.Parser.YardMeta.parse_type(raw_t).to_generic_arg());
            }
            var rest_args = new Gee.ArrayList<Ir.Expr> ();
            for (int i = n_gen; i < call.args.size; i++) {
              rest_args.add(call.args.get(i));
            }
            var targs_str = string.joinv(", ", type_parts.to_array());
            return ctx.stop(@"$rcode<$targs_str> ($(emitter.emit_arg_list (rest_args)))");
          }
        }

        // 2. Calls on `TypeKind.DELEGATE` or registered delegate class (`block.call(...)`, `m_add.call(...)`, `m_add.arity`)
        bool is_delegate = (rkind == TypeKind.DELEGATE ||
                            (rkind == TypeKind.CLASS && ctx.receiver.inferred_type.class_name != null &&
                             emitter.symtab.delegates.has_key(ctx.receiver.inferred_type.class_name)));
        if (!is_delegate) return null;

        if (call.method_name == "arity" && call.args.size == 0) {
          var dname = ctx.receiver.inferred_type.class_name;
          int arity = (dname != null && emitter.symtab.delegates.has_key(dname))
                      ? emitter.symtab.delegates[dname].params.size
                      : 0;
          return ctx.stop(@"$arity");
        }

        if (call.method_name == "call") {
          return ctx.stop(@"$rcode ($(emitter.emit_call_arg_list (call)))");
        }

        return null;
      });
    }
  }
}


