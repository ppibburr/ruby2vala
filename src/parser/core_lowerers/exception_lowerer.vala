namespace Ruby2Vala.Parser {
  public class ExceptionLowerer : NodeLowerer {
    construct {
      description = "Lowers begin/rescue/ensure, def..rescue, expr rescue fallback, raise, and retry";

      lower_expr_node.connect((ref ctx) => {
        if (ctx.is_stopped) return;

        if (ctx.node.type == Prism.NodeType.RESCUE_MODIFIER_NODE) {
          var rm = new Ir.RescueModifierExpr();
          rm.expr = ctx.loader.lower_expr(Prism.Bridge.rescue_mod_expr(ctx.node));
          rm.fallback = ctx.loader.lower_expr(Prism.Bridge.rescue_mod_fallback(ctx.node));
          rm.inferred_type = RbType.unknown();
          ctx.stop_expr(rm);
        }
      });

      lower_stmt_node.connect((ref ctx) => {
        if (ctx.is_stopped) return;

        if (ctx.node.type == Prism.NodeType.RETRY_NODE) {
          ctx.stop_stmt(new Ir.RetryStmt());
          return;
        }

        if (ctx.node.type == Prism.NodeType.BEGIN_NODE) {
          var br = new Ir.BeginRescueStmt();
          unowned Prism.Node? stmts = Prism.Bridge.begin_statements(ctx.node);
          br.try_block = stmts != null ? ctx.loader.lower_block(stmts) : new Ir.Block();

          unowned Prism.Node? rc = Prism.Bridge.begin_rescue_clause(ctx.node);
          while (rc != null) {
            var clause = new Ir.RescueClause();
            unowned Prism.NodeList excs = Prism.Bridge.rescue_exceptions(rc);

            for (size_t i = 0; i < excs.size; i++) {
              clause.exception_types.add(Prism.Bridge.slice(excs.get(i).location).replace("::", "."));
            }
            unowned Prism.Node? ref_node = Prism.Bridge.rescue_reference(rc);

            if (ref_node != null) {
              clause.var_name = Prism.Bridge.slice(ref_node.location);
            }
            unowned Prism.Node? rstmts = Prism.Bridge.rescue_statements(rc);
            clause.body = rstmts != null ? ctx.loader.lower_block(rstmts) : new Ir.Block();

            if (block_has_retry(clause.body))  br.has_retry = true;
            br.rescues.add(clause);
            rc = Prism.Bridge.rescue_subsequent(rc);
          }

          unowned Prism.Node? ec = Prism.Bridge.begin_ensure_clause(ctx.node);

          if (ec != null) {
            unowned Prism.Node? estmts = Prism.Bridge.ensure_statements(ec);
            br.ensure_block = estmts != null ? ctx.loader.lower_block(estmts) : new Ir.Block();
          }

          ctx.stop_stmt(br);
          return;
        }

        // Bare `raise ...` call lowered as a RaiseStmt
        if (ctx.node.type == Prism.NodeType.CALL_NODE) {
          var mname = Prism.Bridge.call_name(ctx.parser, ctx.node);

          if (mname == "raise" && Prism.Bridge.call_receiver(ctx.node) == null) {
            var rs = new Ir.RaiseStmt();

            unowned Prism.NodeList args = (Prism.NodeList )Prism.Bridge.call_arguments(ctx.node);

            if (args.size == 1) {
              rs.error_domain = "RubyError.RUNTIME";
              rs.message_expr = ctx.loader.lower_expr(args.get(0));
            }
            else if (args.size >= 2) {
              var raw_exc = Prism.Bridge.slice(args.get(0).location).replace("::", ".");
              rs.error_domain = map_ruby_error_domain(raw_exc);
              rs.message_expr = ctx.loader.lower_expr(args.get(1));
            }

            ctx.stop_stmt(rs);
          }
        }
      });
    }

    private static string map_ruby_error_domain (string raw) {
      if (raw == "RuntimeError" || raw == "StandardError") return "RubyError.RUNTIME";

      if (raw == "ArgumentError") return "RubyError.ARGUMENT";

      if (raw == "IOError" || raw == "SystemCallError") return "RubyError.IO";
      return raw;       // e.g. `GLib.FileError.FAILED` -> `GLib.FileError.FAILED`
    }

    private static bool block_has_retry (Ir.Block b) {
      foreach (var s in b.statements) {
        if (s is Ir.RetryStmt) return true;

        if (s is Ir.IfStmt) {
          var ifs = (Ir.IfStmt) s;

          if (block_has_retry(ifs.then_block))  return true;

          if (ifs.else_block != null && block_has_retry(ifs.else_block))  return true;
        }
      }
      return false;
    }

  }
}
