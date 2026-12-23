namespace Ruby2Vala.Parser {
  public class RegexAndGlobalsLowerer : NodeLowerer {
    construct {
      description = "Lowers /regex/, $$, $1..$9, $&, $~, and RUBY_PLATFORM";

      lower_expr_node.connect((ref ctx) => {
        if (ctx.is_stopped) return;

        if (ctx.node.type == Prism.NodeType.REGULAR_EXPRESSION_NODE) {
          var rx = new Ir.RegexExpr();
          rx.pattern = Prism.Bridge.regex_pattern(ctx.parser, ctx.node);
          rx.flags = Prism.Bridge.regex_flags(ctx.node);
          rx.inferred_type = new RbType(TypeKind.REGEX);
          ctx.stop_expr(rx);
          return;
        }

        if (ctx.node.type == Prism.NodeType.GLOBAL_VARIABLE_READ_NODE) {
          var g = new Ir.GlobalRefExpr();
          g.name = Prism.Bridge.global_var_name(ctx.parser, ctx.node);
          g.inferred_type = (g.name == "$$") ? RbType.int64() : RbType.string();
          ctx.stop_expr(g);
          return;
        }

        if (ctx.node.type == Prism.NodeType.INTERPOLATED_REGULAR_EXPRESSION_NODE) {
          var irx = new Ir.InterpRegexExpr();
          irx.pattern_expr = ctx.loader.lower_interp_parts(Prism.Bridge.interp_regex_parts(ctx.node));
          irx.flags = Prism.Bridge.regex_flags(ctx.node);
          irx.inferred_type = new RbType(TypeKind.REGEX);
          ctx.stop_expr(irx);
          return;
        }

        if (ctx.node.type == Prism.NodeType.NUMBERED_REFERENCE_READ_NODE) {
          uint32 num = Prism.Bridge.numbered_ref_number(ctx.node);
          var g = new Ir.GlobalRefExpr();
          g.name = @"$$$num";
          var st = RbType.string();
          st.is_nullable = true;
          g.inferred_type = st;
          ctx.stop_expr(g);
          return;
        }

        if (ctx.node.type == Prism.NodeType.BACK_REFERENCE_READ_NODE) {
          var g = new Ir.GlobalRefExpr();
          g.name = Prism.Bridge.back_ref_name(ctx.parser, ctx.node);
          var st = RbType.string();
          st.is_nullable = true;
          g.inferred_type = st;
          ctx.stop_expr(g);
          return;
        }

        if (ctx.node.type == Prism.NodeType.CONSTANT_READ_NODE) {
          var cname = Prism.Bridge.constant_name_from_node(ctx.parser, ctx.node);

          if (cname == "RUBY_PLATFORM") {
            ctx.stop_expr(new Ir.LiteralExpr(RbType.string(), "\"vala\""));
          }
        }
      });
    }
  }
}
