namespace Ruby2Vala.Parser {
  public struct NodeLowerContext {
    public unowned Prism.Parser parser;
    public unowned Prism.Node node;
    public PrismLoader loader;
    public Ir.Expr? lowered_expr;
    public Ir.Stmt? lowered_stmt;
    public bool is_stopped;

    public Ir.Expr? stop_expr(Ir.Expr e) {
      if (!is_stopped) lowered_expr = e;
      is_stopped = true;
      return lowered_expr;
    }

    public Ir.Stmt? stop_stmt(Ir.Stmt s) {
      if (!is_stopped) lowered_stmt = s;
      is_stopped = true;
      return lowered_stmt;
    }
  }

  public class NodeLowerer : Object {
    public static GLib.GenericArray<NodeLowerer> lowerers {
      get; set; default = new GLib.GenericArray<NodeLowerer> ();
    }
    public string? description { get; construct set; }

    construct {
      _lowerers.add(this);
    }

    public NodeLowerer(string? desc = null) {
      Object(description : desc);
    }

    public virtual signal void lower_expr_node (ref NodeLowerContext ctx);
    public virtual signal void lower_stmt_node (ref NodeLowerContext ctx);

  }
}
