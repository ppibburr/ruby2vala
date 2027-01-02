namespace RubyRuntime {
  public class RbValue {
    private enum Tag { NIL, INT, FLOAT, BOOL, STRING, OBJECT, INSTANCE }
    private Tag _tag = Tag.NIL;
    private int64 _i;
    private double _f;
    private bool _b;
    private string? _s;
    private Object? _obj;
    private BasicObjectInstance? _inst;

    private static RbValue? _nil_singleton = null;
    private static RbValue? _true_singleton = null;
    private static RbValue? _false_singleton = null;

    public static RbValue NIL {
      get {
        if (_nil_singleton == null) _nil_singleton = new RbValue ();
        return _nil_singleton;
      }
    }

    public static RbValue TRUE {
      get {
        if (_true_singleton == null) _true_singleton = new RbValue.from_bool (true);
        return _true_singleton;
      }
    }

    public static RbValue FALSE {
      get {
        if (_false_singleton == null) _false_singleton = new RbValue.from_bool (false);
        return _false_singleton;
      }
    }

    public static RbValue of_bool (bool v) {
      return v ? TRUE : FALSE;
    }

    public RbValue () {
      _tag = Tag.NIL;
    }

    public static bool equals (RbValue? a, RbValue? b) {
      if (a == null && b == null) return true;
      if (a == null || b == null) return false;
      if (a.is_nil () && b.is_nil ()) return true;
      if (a.is_nil () || b.is_nil ()) return false;
      if (a.is_int () && b.is_int ()) return a.to_i () == b.to_i ();
      if ((a.is_int () || a.is_float ()) && (b.is_int () || b.is_float ())) {
        return a.to_f () == b.to_f ();
      }
      if (a.is_bool () && b.is_bool ()) return a.to_b () == b.to_b ();
      if (a.is_string () && b.is_string ()) return a.to_s () == b.to_s ();
      if (a.is_instance () || b.is_instance ()) return a.as_instance () == b.as_instance ();
      return a.as_object () == b.as_object ();
    }


    public RbValue.from_int (int64 v) {
      _tag = Tag.INT; _i = v;
    }

    public RbValue.from_float (double v) {
      _tag = Tag.FLOAT; _f = v;
    }

    public RbValue.from_bool (bool v) {
      _tag = Tag.BOOL; _b = v;
    }

    public RbValue.from_string (string v) {
      _tag = Tag.STRING; _s = v;
    }

    public RbValue.from_object (Object? v) {
      if (v == null) {
        _tag = Tag.NIL;
      } else {
        _tag = Tag.OBJECT;
        _obj = v;
      }
    }

    public RbValue.from_instance (BasicObjectInstance? v) {
      if (v == null) {
        _tag = Tag.NIL;
      } else {
        _tag = Tag.INSTANCE;
        _inst = v;
      }
    }

    public BasicObjectInstance? as_instance () {
      return _inst;
    }

    public bool is_nil () {
      return _tag == Tag.NIL ||
             (_tag == Tag.OBJECT && _obj == null) ||
             (_tag == Tag.INSTANCE && _inst == null);
    }

    public bool is_int () {
      return _tag == Tag.INT;
    }

    public bool is_float () {
      return _tag == Tag.FLOAT;
    }

    public bool is_bool () {
      return _tag == Tag.BOOL;
    }

    public bool is_string () {
      return _tag == Tag.STRING;
    }

    public bool is_object () {
      return _tag == Tag.OBJECT && _obj != null;
    }

    public bool is_instance () {
      return _tag == Tag.INSTANCE && _inst != null;
    }

    public bool to_b () {
      if (_tag == Tag.NIL) return false;
      if (_tag == Tag.BOOL) return _b;
      if (_tag == Tag.OBJECT) return _obj != null;
      if (_tag == Tag.INSTANCE) return _inst != null;
      return true;
    }

    // Ruby truthiness: only null (nil) and false are falsy!
    public static bool is_truthy (RbValue? val) {
      if (val == null) return false;
      return val.to_b ();
    }

    public Object? as_object () {
      return _obj;
    }

    // Standard Ruby #to_xxx coercions
    public int64 to_i () {
      switch (_tag) {
      case Tag.INT :    return _i;

      case Tag.FLOAT :  return (int64) _f;

      case Tag.STRING : return int64.parse(_s ?? "0");

      case Tag.BOOL:   return _b ? 1 : 0;

      default:         return 0;
      }
    }

    public string to_s () {
      switch (_tag) {
      case Tag.INT:    return _i.to_string();

      case Tag.FLOAT:  return _f.to_string();

      case Tag.BOOL:   return _b.to_string();

      case Tag.STRING: return _s ?? "";

      default:
        if (_obj != null) return _obj.get_type ().name ();
        if (_inst != null) return GLib.Type.from_instance (_inst).name ();
        return "";
      }
    }

    public string to_string () {
      return to_s();
    }

    // Dynamic fallback operator example
    public owned RbValue add (RbValue? other) {
      if (other == null) return this;

      if (_tag == Tag.INT && other._tag == Tag.INT)
        return new RbValue.from_int(_i + other._i);

      if (_tag == Tag.STRING || other._tag == Tag.STRING)
        return new RbValue.from_string(this.to_s() + other.to_s());
      return new RbValue.from_float(this.to_f() + other.to_f());
    }

    public double to_f () {
      return _tag == Tag.FLOAT ? _f : (double) to_i();
    }
    
    public RbValue @get (RbValue key) {
      if (_tag == Tag.OBJECT && _obj != null) {
        if (key.is_int ()) {
          int idx = (int) key.to_i ();
          if (_obj is Gee.List) {
            var raw_list = (Gee.ArrayList<void*>) _obj;
            var etype = raw_list.element_type;
            if (idx < 0) idx += raw_list.size;
            if (idx < 0 || idx >= raw_list.size) return RbValue.NIL;

            if (etype == typeof (RbValue)) {
              var list = (Gee.ArrayList<RbValue>) _obj;
              return list.get (idx) ?? RbValue.NIL;
            }
            if (etype == typeof (int64)) {
              var list = (Gee.ArrayList<int64?>) _obj;
              var v = list.get (idx);
              return v != null ? new RbValue.from_int (v) : RbValue.NIL;
            }
            if (etype == typeof (double)) {
              var list = (Gee.ArrayList<double?>) _obj;
              var v = list.get (idx);
              return v != null ? new RbValue.from_float (v) : RbValue.NIL;
            }
            if (etype == typeof (bool)) {
              var list = (Gee.ArrayList<bool?>) _obj;
              var v = list.get (idx);
              return v != null ? RbValue.of_bool (v) : RbValue.NIL;
            }
            if (etype == typeof (string)) {
              var list = (Gee.ArrayList<string>) _obj;
              var v = list.get (idx);
              return v != null ? new RbValue.from_string (v) : RbValue.NIL;
            }
            if (etype.is_a (typeof (Object))) {
              var list = (Gee.ArrayList<Object>) _obj;
              var v = list.get (idx);
              return v != null ? new RbValue.from_object (v) : RbValue.NIL;
            }
          }
        }
        else if (key.is_string ()) {
          var k = key.to_s ();
          if (_obj is Gee.Map) {
            var raw_map = (Gee.HashMap<string, void*>) _obj;
            var vtype = raw_map.value_type;
            if (vtype == typeof (RbValue)) {
              var map = (Gee.HashMap<string, RbValue>) _obj;
              return map.get (k) ?? RbValue.NIL;
            }
            if (vtype == typeof (string)) {
              var map = (Gee.HashMap<string, string>) _obj;
              var v = map.get (k);
              return v != null ? new RbValue.from_string (v) : RbValue.NIL;
            }
            if (vtype == typeof (int64)) {
              var map = (Gee.HashMap<string, int64?>) _obj;
              var v = map.get (k);
              return v != null ? new RbValue.from_int (v) : RbValue.NIL;
            }
          }
        }
      }
      return RbValue.NIL;
    }
    
    // Unpacks a dynamic RbValue wrapping a Gee.List into a uniform Gee.ArrayList<RbValue>
    public Gee.ArrayList<RbValue> to_list () {
      var out_list = new Gee.ArrayList<RbValue> ();
      if (_obj is Gee.List) {
        var raw_list = (Gee.List) _obj;
        var etype = raw_list.element_type;
        if (etype == typeof (RbValue)) {
          foreach (var el in (Gee.List<RbValue>) _obj) {
            out_list.add (el ?? RbValue.NIL);
          }
        } else if (etype == typeof (string)) {
          foreach (var el in (Gee.List<string>) _obj) {
            out_list.add (el != null ? new RbValue.from_string (el) : RbValue.NIL);
          }
        } else if (etype == typeof (int64)) {
          foreach (var el in (Gee.List<int64?>) _obj) {
            out_list.add (el != null ? new RbValue.from_int (el) : RbValue.NIL);
          }
        } else if (etype == typeof (double)) {
          foreach (var el in (Gee.List<double?>) _obj) {
            out_list.add (el != null ? new RbValue.from_float (el) : RbValue.NIL);
          }
        } else if (etype == typeof (bool)) {
          foreach (var el in (Gee.List<bool?>) _obj) {
            out_list.add (el != null ? RbValue.of_bool (el) : RbValue.NIL);
          }
        } else if (etype.is_a (typeof (Object))) {
          foreach (var el in (Gee.List<Object>) _obj) {
            out_list.add (el != null ? new RbValue.from_object (el) : RbValue.NIL);
          }
        }
      }
      return out_list;
    }

    // Unpacks a dynamic RbValue wrapping a Gee.Map into Gee.HashMap<string, string>
    public Gee.HashMap<string, string> to_string_map () {
      var out_map = new Gee.HashMap<string, string> ();
      if (_obj is Gee.Map) {
        var raw_map = (Gee.Map) _obj;
        if (raw_map.value_type == typeof (string)) {
          foreach (var e in ((Gee.Map<string, string>) _obj).entries) {
            out_map.set (e.key, e.value ?? "");
          }
        } else if (raw_map.value_type == typeof (RbValue)) {
          foreach (var e in ((Gee.Map<string, RbValue>) _obj).entries) {
            out_map.set (e.key, e.value != null ? e.value.to_s () : "");
          }
        }
      }
      return out_map;
    }

    // Unpacks a dynamic RbValue wrapping a Gee.List (or scalar string) into Gee.ArrayList<string>
    public Gee.ArrayList<string> to_string_list () {
      var out_list = new Gee.ArrayList<string> ();
      if (_obj is Gee.List) {
        var raw_list = (Gee.List) _obj;
        if (raw_list.element_type == typeof (string)) {
          foreach (var el in (Gee.List<string>) _obj) {
            if (el != null) out_list.add (el);
          }
        } else if (raw_list.element_type == typeof (RbValue)) {
          foreach (var el in (Gee.List<RbValue>) _obj) {
            if (el != null) out_list.add (el.to_s ());
          }
        }
      } else if (!is_nil ()) {
        out_list.add (to_s ());
      }
      return out_list;
    }


  }
  
  // =========================================================================
  // 5. Process Exit Lifecycle (`exit`, `exit!`, `at_exit`) & Subprocess Status
  // =========================================================================
  public delegate void ExitFunc ();
  private class ExitHook : GLib.Object {
    public ExitFunc fn;
    public ExitHook (owned ExitFunc fn) {
      this.fn = (owned) fn;
    }
  }
  private static Gee.ArrayList<ExitHook>? _at_exit_hooks = null;
  public static int64 last_status = 0;

  public static void at_exit (owned ExitFunc fn) {
    if (_at_exit_hooks == null) {
      _at_exit_hooks = new Gee.ArrayList<ExitHook> ();
    }
    _at_exit_hooks.add (new ExitHook ((owned) fn));
  }

  public static void run_at_exit () {
    if (_at_exit_hooks == null) return;
    while (_at_exit_hooks.size > 0) {
      var hook = _at_exit_hooks.remove_at (_at_exit_hooks.size - 1);
      hook.fn ();
    }
  }

  public static void exit (int status = 0) {
    run_at_exit ();
    GLib.Process.exit (status);
  }

  public static void exit_bang (int status = 1) {
    GLib.Process.exit (status);
  }
 
}
