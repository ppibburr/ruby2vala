namespace Ruby {
  namespace Rack {
    public delegate RubyRuntime.RbValue HandlerFunc (Gee.HashMap<string, string> env);

    public interface Application : RubyRuntime.ObjectInstance {
      public abstract RubyRuntime.RbValue call (Gee.HashMap<string, string> env);
    }

    [Compact]
    internal class _FnBox {
      public HandlerFunc fn;
      public _FnBox (owned HandlerFunc fn) {
        this.fn = (owned) fn;
      }
    }

    public class ProcApp : RubyRuntime.ObjectInstance, Application {
      private _FnBox _box;

      public ProcApp (owned HandlerFunc fn) {
        this._box = new _FnBox ((owned) fn);
      }

      public virtual RubyRuntime.RbValue call (Gee.HashMap<string, string> env) {
        return this._box.fn (env);
      }
    }
  }
}
