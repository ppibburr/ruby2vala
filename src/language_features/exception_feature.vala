namespace Ruby2Vala {
  public class ExceptionLanguageFeature : LanguageFeature {
    construct {
      description = "Exception handling";
      node_lowerer = new Parser.ExceptionLowerer();
      call_inferer = new Sema.ExceptionCallInferer();
      call_emitter = new Ruby2Vala.ExceptionCallEmitter();
    }

    internal override RbType? infer_expr(Sema.TypeAnalyzer ta, Ir.Expr expr, Sema.Scope scope) {
      if (expr is Ir.RescueModifierExpr) {
        stdout.printf(@"EXCEPTION: \n"); // never emitted
        var rm = mkrm(expr);
        ta.rescue_depth++;
        var t1 = ta.infer_expr(rm.expr, scope);
        ta.rescue_depth--;
        var t2 = ta.infer_expr(rm.fallback, scope);

        if (t1.kind == TypeKind.VOID) {
          rm.inferred_type = t2.as_nullable();
        }
        else {
          rm.inferred_type = RbType.unify(t1, t2);
        }

        return rm.inferred_type;
      }
      return null;
    }

    private Ir.RescueModifierExpr mkrm(Ir.Expr e) {
      return (Ir.RescueModifierExpr)e;
    }

    internal override string? emit_expr_unwrapped(Codegen.ValaEmitter emitter, Ir.Expr expr) {
      if (expr is Ir.RescueModifierExpr) {
        var rm = mkrm(expr);
        var tmp = @"_rescue_$(emitter.temp_counter++)";
        var vtype = rm.inferred_type.to_vala_type();
        emitter.emit_pre_stmt(@"$vtype $tmp;");
        emitter.emit_pre_stmt("try {");

        if (rm.expr.inferred_type.kind == TypeKind.VOID) {
          emitter.emit_pre_stmt(@"    $(emitter.emit_expr (rm.expr));");
          emitter.emit_pre_stmt(@"    $tmp = null;");
        }
        else {
          emitter.emit_pre_stmt(@"    $tmp = $(emitter.emit_expr (rm.expr));");
        }

        emitter.emit_pre_stmt(@"} catch (GLib.Error _err_$(emitter.temp_counter++)) {");
        emitter.emit_pre_stmt(@"    $tmp = $(emitter.emit_expr (rm.fallback));");
        emitter.emit_pre_stmt("}");
        return tmp;
      }

      return null;
    }

  }
}
