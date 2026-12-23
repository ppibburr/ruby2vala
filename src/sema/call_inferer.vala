namespace Ruby2Vala.Sema {
  public struct CallInferContext {
    public Ir.CallExpr call;
    public RbType? recv_type;
    public Scope scope;
    public TypeAnalyzer analyzer;
    public RbType? inferred;
    public bool is_stopped;

    public RbType? stop (RbType t) {
      if (!is_stopped) {
        inferred = t;
        call.inferred_type = t;
      }
      is_stopped = true;
      return inferred;
    }

  }

  public class CallInferer : Object {
    public static GLib.GenericArray<CallInferer> inferers {
      get; set; default = new GLib.GenericArray<CallInferer> ();
    }
    public string? _desc = null;
    public string? description { get { return this._desc ?? get_type().name(); } set { this._desc = value ?? get_type().name();;}}

    construct {
      _inferers.add(this);
    }

    public CallInferer(string? desc = null) {
      Object(description : desc);
    }

    public virtual signal void infer (ref CallInferContext ctx);

  }
}
