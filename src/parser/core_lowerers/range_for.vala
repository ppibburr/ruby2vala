namespace Ruby2Vala.Parser {
  public class RangeAndForLowerer : NodeLowerer {
    construct {
      description = "Lowers Range (1..10) and for-in loops";

      lower_expr_node.connect((ref ctx) => {
        if (ctx.node.type != Prism.NodeType.RANGE_NODE) return;

        var r = new Ir.RangeExpr();
        unowned Prism.Node? l = Prism.Bridge.range_left(ctx.node);
        unowned Prism.Node? rt = Prism.Bridge.range_right(ctx.node);
        r.start_expr = l != null ? ctx.loader.lower_expr(l) : new Ir.LiteralExpr(RbType.int64(), "0");
        r.end_expr = rt != null ? ctx.loader.lower_expr(rt) : new Ir.LiteralExpr(RbType.int64(), "0");
        r.is_exclusive = Prism.Bridge.range_exclude_end(ctx.node);
        r.inferred_type = new RbType(TypeKind.RANGE);
        ctx.stop_expr(r);
      });

      lower_stmt_node.connect((ref ctx) => {
        if (ctx.node.type != Prism.NodeType.FOR_NODE) return;

        var f = new Ir.ForStmt();

        f.var_name = Prism.Bridge.for_var_name(ctx.parser, ctx.node);
        // `for_collection` is any Ruby expression (Range, Array, method call, etc.)
        unowned Prism.Node? col = Prism.Bridge.for_collection(ctx.node);
        f.collection = col != null ? ctx.loader.lower_expr(col) : new Ir.ArrayExpr();
        //stdout.printf ("col.type=%d, PAREN=%d, RANGE=%d\n", (int) col.type, (int) Prism.NodeType.PARENTHESES_NODE, (int) Prism.NodeType.RANGE_NODE);

        //stdout.printf ("FOR collection type: %s\n", f.collection.get_type ().name ());
        f.body = ctx.loader.lower_block(Prism.Bridge.for_statements(ctx.node));
        f.elem_type = RbType.unknown();
        ctx.stop_stmt(f);
      });
    }
  }
}
