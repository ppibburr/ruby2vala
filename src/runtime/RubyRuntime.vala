namespace RubyRuntime {
  public errordomain RubyError {
    RUNTIME,
    ARGUMENT,
    IO,
    STANDARD
  }

  public delegate void TapCallback<T> (T val);
  public delegate R ThenCallback<T, R> (T val);

  public static T tap<T> (T val, TapCallback<T> cb) {
    cb (val);
    return val;
  }

  public static R yield_self<T, R> (T val, ThenCallback<T, R> cb) {
    return cb (val);
  }
  
  public static bool list_contains<T> (Gee.List<T> list, T item) {
    return list_index<T> (list, item) != null;
  }
  
  
  public static Gee.ArrayList<T> collection_to_list<T> (Gee.Collection<T> col) {
    var list = new Gee.ArrayList<T> ();
    foreach (var item in col) {
      list.add (item);
    }
    return list;
  }
  
  public static T list_at<T> (Gee.List<T> list, int64 idx) {
    int i = (int) (idx < 0 ? list.size + idx : idx);
    return list.get (i);
  }
  
  public static bool list_eq<G> (Gee.List<G> a, Gee.List<G> b) {
    if (a == b) return true;
    if (a.size != b.size) return false;
    var eq = Gee.Functions.get_equal_func_for (typeof (G));
    for (int i = 0; i < a.size; i++) {
      if (!eq (a.get (i), b.get (i))) return false;
    }
    return true;
  }

  
  
  public static Gee.ArrayList<G> list_slice_incl<G> (Gee.List<G> list, int64 start, int64 end) {
    var res = new Gee.ArrayList<G> ();
    int64 len = (int64) list.size;
    int64 s = start < 0 ? len + start : start;
    int64 e = end < 0 ? len + end : end;
    if (s < 0) s = 0;
    if (e >= len) e = len - 1;
    for (int64 i = s; i <= e; i++) {
      res.add (list.get ((int) i));
    }
    return res;
  }

  public static Gee.ArrayList<G> list_slice_excl<G> (Gee.List<G> list, int64 start, int64 end) {
    return list_slice_incl<G> (list, start, end - 1);
  }

  
  public static string[] _argv_;
  public static string _program_;
  public static void init (string[]? argv=null) {
    _program_ = argv.length > 0 ? argv[0] : GLib.Environment.get_prgname();
    _argv_    = argv.length > 1 ? argv[1 : argv.length] : new string[0];
  }

  public static string sprintf_strings (string fmt, Gee.List<string>? list) {
    var items = new Gee.ArrayList<RbValue> ();

    if (list != null) {
      foreach (var s in list) items.add(new RbValue.from_string(s));
    }
    return sprintf_list(fmt, items);
  }

  public static string sprintf_ints (string fmt, Gee.List<int64?>? list) {
    var items = new Gee.ArrayList<RbValue> ();

    if (list != null) {
      foreach (var n in list) items.add(new RbValue.from_int(n ?? 0));
    }
    return sprintf_list(fmt, items);
  }

  public static string sprintf_floats (string fmt, Gee.List<double?>? list) {
    var items = new Gee.ArrayList<RbValue> ();

    if (list != null) {
      foreach (var f in list) items.add(new RbValue.from_float(f ?? 0.0));
    }
    return sprintf_list(fmt, items);
  }

  public static string sprintf_list (string fmt, Gee.List<RbValue>? items) {
    if (items == null) return fmt;

    var sb = new StringBuilder();
    int arg_idx = 0;
    int i = 0;

    while (i < fmt.length) {
      if (fmt[i] != '%') {
        sb.append_c(fmt[i]);
        i++;
        continue;
      }

      if (i + 1 < fmt.length && fmt[i + 1] == '%') {
        sb.append_c('%');
        i += 2;
        continue;
      }

      int start = i;
      i++;
      while (i < fmt.length && (fmt[i] == '-' || fmt[i] == '+' || fmt[i] == ' ' || fmt[i] == '#' || fmt[i] == '0')) i++;
      while (i < fmt.length && fmt[i].isdigit())  i++;

      if (i < fmt.length && fmt[i] == '.') {
        i++;
        while (i < fmt.length && fmt[i].isdigit())  i++;
      }
      while (i < fmt.length && (fmt[i] == 'l' || fmt[i] == 'h' || fmt[i] == 'z')) i++;

      if (i >= fmt.length) {
        sb.append(fmt.substring(start));
        break;
      }

      char spec = fmt[i];
      string token = fmt.substring(start, (i - start) + 1);
      i++;

      var val = arg_idx < items.size ? items.get(arg_idx++) : new RbValue();
      switch (spec) {
      case 's'
        : sb.append(token.printf(val.to_s()));
        break;

      case 'd'
        : case 'i'
        : case 'u'
        : case 'x'
        : case 'X':
      case 'o':
        sb.append(token.printf((int) val.to_i()));
        break;

      case 'f':
      case 'F':
      case 'e':
      case 'E':
      case 'g':
      case 'G':
        sb.append(token.printf(val.to_f()));
        break;

      case 'c':
        sb.append(token.printf((char) val.to_i()));
        break;

      default:
        sb.append(token);
        break;
      }
    }
    return sb.str;
  }

  public static string[] to_strv (Gee.List<string> list) {
    string[] res = new string[list.size];

    for (int i = 0; i < list.size; i++) {
      res[i] = list.get(i);
    }
    return res;
  }
  
  public static string string_sub (string s, string pat, string rep) {
    if (pat.length == 0) return rep + s;
    int idx = s.index_of (pat);
    if (idx < 0) return s;
    return s.substring (0, idx) + rep + s.substring (idx + pat.length);
  }
  
  public static string string_repeat (string s, int64 count) {
    if (count <= 0 || s.length == 0) return "";
    if (count == 1) return s;
    var sb = new GLib.StringBuilder.sized ((size_t) (s.length * count));
    for (int64 i = 0; i < count; i++) {
      sb.append (s);
    }
    return sb.str;
  }
  
  
  public static string string_slice (string s, int64 start, int64 end, bool exclusive) {
    long len = s.length;
    long st = (long) (start < 0 ? len + start : start);
    long en = (long) (end < 0 ? len + end : end);

    if (!exclusive) {
      en += 1;
    }

    if (st < 0) st = 0;
    if (st > len) st = len;
    if (en < st) en = st;
    if (en > len) en = len;

    return s.slice (st, en);
  }

  public static Gee.ArrayList<T> json_parse_array<T> (string json_str) throws GLib.Error {
    var list = new Gee.ArrayList<T> ();
    var parser = new Json.Parser ();
    parser.load_from_data (json_str, -1);
    var root = parser.get_root ();
    if (root != null && root.get_node_type () == Json.NodeType.ARRAY) {
      foreach (unowned Json.Node el in root.get_array ().get_elements ()) {
        var obj = Json.gobject_deserialize (typeof (T), el);
        if (obj != null) {
          list.add ((T) obj);
        }
      }
    }
    return list;
  }
  
  public static T list_set<T> (Gee.List<T> list, int64 idx, T val) {
    int i = (int) (idx < 0 ? list.size + idx : idx);
    list.set (i, val);
    return val;
  }
  
  
  public static int64? list_index<T> (Gee.List<T> list, T item) {
    if (typeof (T) == typeof (int64)) {
      int64 target = *(int64*) item;
      for (int i = 0; i < list.size; i++) {
        var el = list.get (i);
        if (el != null && *(int64*) el == target) return (int64?) i;
      }
      return null;
    }
    if (typeof (T) == typeof (double)) {
      double target = *(double*) item;
      for (int i = 0; i < list.size; i++) {
        var el = list.get (i);
        if (el != null && *(double*) el == target) return (int64?) i;
      }
      return null;
    }
    if (typeof (T) == typeof (bool)) {
      bool target = (bool) item;
      for (int i = 0; i < list.size; i++) {
        if ((bool) list.get (i) == target) return (int64?) i;
      }
      return null;
    }
    int idx = list.index_of (item);
    return idx >= 0 ? (int64?) idx : null;
  }



  public static int64? array_index<T> (T[] arr, T item) {
    var eq = Gee.Functions.get_equal_func_for (typeof (T));
    for (int i = 0; i < arr.length; i++) {
      if (eq (arr[i], item)) {
        return (int64?) i;
      }
    }
    return null;
  }
  
  public static int64? string_index (string s, string needle, int64 offset = 0) {
    int idx = s.index_of (needle, (int) offset);
    return idx >= 0 ? (int64?) idx : null;
  }


    public static int64 file_size (string path) {
      try {
        var info = GLib.File.new_for_path (path).query_info (
          GLib.FileAttribute.STANDARD_SIZE,
          GLib.FileQueryInfoFlags.NONE
        );
        return (int64) info.get_size ();
      } catch (GLib.Error e) {
        return 0;
      }
    }

    public static int64? regex_match_index (GLib.Regex rx, string str, out GLib.MatchInfo match_info) {
      if (rx.match (str, 0, out match_info)) {
        int start_pos = 0;
        int end_pos = 0;
        if (match_info.fetch_pos (0, out start_pos, out end_pos)) {
          return (int64?) start_pos;
        }
        return (int64?) 0;
      }
      return null;
    }
    
    public delegate void EachFunc<T> (T item) throws GLib.Error;
  public delegate bool PredFunc<T> (T item) throws GLib.Error;
  public delegate U MapFunc<T, U> (T item) throws GLib.Error;
  public delegate A ReduceFunc<A, T> (A acc, T item) throws GLib.Error;

  [CCode (ref_function = "ruby_runtime_basic_object_ref", unref_function = "ruby_runtime_basic_object_unref")]
  public interface BasicObject {
    public abstract unowned BasicObject @ref ();
    public abstract void unref ();

    public abstract bool is_equal (BasicObject? other);
    public abstract bool is_not_equal (BasicObject? other);

    public virtual uint hash () {
      return GLib.direct_hash (this);
    }

    public virtual bool equal_to (BasicObject? other) {
      return this == other;
    }

    public static uint gee_hash (BasicObject item) {
      return item.hash ();
    }

    public static bool gee_equal (BasicObject a, BasicObject b) {
      return a.equal_to (b);
    }
  }

  public interface RubyObject : BasicObject {
    public abstract unowned string class_name { get; }
    public abstract bool is_a (GLib.Type t);
  }

  // --- Branch A: Lightweight Fundamental TypeInstance Tree ---
  public class BasicObjectInstance : BasicObject {
    [CCode (cname = "ruby_runtime_basic_object_instance_ref")]
    private static extern void* _self_ref (void* inst);

    [CCode (cname = "ruby_runtime_basic_object_instance_unref")]
    private static extern void _self_unref (void* inst);

    private unowned BasicObject BasicObject.@ref () {
      return (BasicObject) _self_ref (this);
    }

    private void BasicObject.unref () {
      _self_unref (this);
    }

    public virtual bool is_equal (BasicObject? other) {
      return this == other;
    }

    public virtual bool is_not_equal (BasicObject? other) {
      return !is_equal (other);
    }
  }

  public class ObjectInstance : BasicObjectInstance, BasicObject, RubyObject {
    public virtual unowned string class_name {
      get { return GLib.Type.from_instance (this).name (); }
    }

    public virtual bool is_a (GLib.Type t) {
      return GLib.Type.from_instance (this).is_a (t);
    }
  }

  // --- Branch B: Virtual Middle Interface + Concrete GLib.Object Base ---
  public interface ObjectMiddle : GLib.Object, BasicObject, RubyObject {
    public virtual bool is_equal (BasicObject? other) {
      return this == other;
    }

    public virtual bool is_not_equal (BasicObject? other) {
      return !is_equal (other);
    }

    public virtual unowned string class_name {
      get { return this.get_type ().name (); }
    }

    public virtual bool is_a (GLib.Type t) {
      return this.get_type ().is_a (t);
    }
  }

public class RubyFullObject : GLib.Object, BasicObject, RubyObject, ObjectMiddle {
private unowned BasicObject BasicObject.@ref () {
base.@ref ();
return this;
}
private void BasicObject.unref () {
base.unref ();
}
public virtual bool is_equal (BasicObject? other) {
return this == other;
}
public virtual bool is_not_equal (BasicObject? other) {
return !is_equal (other);
}
public virtual unowned string class_name {
get { return this.get_type ().name (); }
}
public virtual bool is_a (GLib.Type t) {
return this.get_type ().is_a (t);
}
}


  // =========================================================================
  // 2. Dual-Branch Enumerable<T> & Concrete Enumerator<G>
  // =========================================================================
  [GenericAccessors]
  public interface Enumerable<T> {
    public abstract void each (EachFunc<T> block) throws GLib.Error;
    public abstract Gee.ArrayList<T> to_a () throws GLib.Error;
    public abstract Gee.ArrayList<U> map<U> (MapFunc<T, U> block) throws GLib.Error;
    public abstract Gee.ArrayList<T> select (PredFunc<T> block) throws GLib.Error;
    public abstract Gee.ArrayList<T> reject (PredFunc<T> block) throws GLib.Error;
    public abstract T? find (PredFunc<T> block) throws GLib.Error;
    public abstract bool any (PredFunc<T>? block = null) throws GLib.Error;
    public abstract bool all (PredFunc<T>? block = null) throws GLib.Error;
    public abstract int64 count (PredFunc<T>? block = null) throws GLib.Error;
    public abstract A reduce<A> (A initial, ReduceFunc<A, T> block) throws GLib.Error;
  }

  // Branch A virtual mixin for lightweight ObjectInstance subclasses
  [GenericAccessors]
  public interface ObjectEnumerable<T> : ObjectInstance, Enumerable<T> {
    public virtual Gee.ArrayList<T> to_a () throws GLib.Error {
      var res = new Gee.ArrayList<T> ();
      this.each ((item) => { res.add (item); });
      return res;
    }

    public virtual Gee.ArrayList<U> map<U> (MapFunc<T, U> block) throws GLib.Error {
      var res = new Gee.ArrayList<U> ();
      this.each ((item) => { res.add (block (item)); });
      return res;
    }

    public virtual Gee.ArrayList<T> select (PredFunc<T> block) throws GLib.Error {
      var res = new Gee.ArrayList<T> ();
      this.each ((item) => { if (block (item)) res.add (item); });
      return res;
    }

    public virtual Gee.ArrayList<T> reject (PredFunc<T> block) throws GLib.Error {
      var res = new Gee.ArrayList<T> ();
      this.each ((item) => { if (!block (item)) res.add (item); });
      return res;
    }

    public virtual T? find (PredFunc<T> block) throws GLib.Error {
      T? found = null;
      bool matched = false;
      this.each ((item) => {
        if (!matched && block (item)) {
          found = item;
          matched = true;
        }
      });
      return found;
    }

    public virtual bool any (PredFunc<T>? block = null) throws GLib.Error {
      bool matched = false;
      this.each ((item) => {
        if (!matched && (block == null || block (item))) matched = true;
      });
      return matched;
    }

    public virtual bool all (PredFunc<T>? block = null) throws GLib.Error {
      bool ok = true;
      this.each ((item) => {
        if (ok && block != null && !block (item)) ok = false;
      });
      return ok;
    }

    public virtual int64 count (PredFunc<T>? block = null) throws GLib.Error {
      int64 n = 0;
      this.each ((item) => {
        if (block == null || block (item)) n++;
      });
      return n;
    }

    public virtual A reduce<A> (A initial, ReduceFunc<A, T> block) throws GLib.Error {
      A acc = initial;
      this.each ((item) => { acc = block (acc, item); });
      return acc;
    }
  }

  // Branch B virtual mixin for GLib.Object subclasses
  [GenericAccessors]
  public interface EnumerableImplementor<T> : GLib.Object, Enumerable<T> {
    public virtual Gee.ArrayList<T> to_a () throws GLib.Error {
      var res = new Gee.ArrayList<T> ();
      this.each ((item) => { res.add (item); });
      return res;
    }

    public virtual Gee.ArrayList<U> map<U> (MapFunc<T, U> block) throws GLib.Error {
      var res = new Gee.ArrayList<U> ();
      this.each ((item) => { res.add (block (item)); });
      return res;
    }

    public virtual Gee.ArrayList<T> select (PredFunc<T> block) throws GLib.Error {
      var res = new Gee.ArrayList<T> ();
      this.each ((item) => { if (block (item)) res.add (item); });
      return res;
    }

    public virtual Gee.ArrayList<T> reject (PredFunc<T> block) throws GLib.Error {
      var res = new Gee.ArrayList<T> ();
      this.each ((item) => { if (!block (item)) res.add (item); });
      return res;
    }

    public virtual T? find (PredFunc<T> block) throws GLib.Error {
      T? found = null;
      bool matched = false;
      this.each ((item) => {
        if (!matched && block (item)) {
          found = item;
          matched = true;
        }
      });
      return found;
    }

    public virtual bool any (PredFunc<T>? block = null) throws GLib.Error {
      bool matched = false;
      this.each ((item) => {
        if (!matched && (block == null || block (item))) matched = true;
      });
      return matched;
    }

    public virtual bool all (PredFunc<T>? block = null) throws GLib.Error {
      bool ok = true;
      this.each ((item) => {
        if (ok && block != null && !block (item)) ok = false;
      });
      return ok;
    }

    public virtual int64 count (PredFunc<T>? block = null) throws GLib.Error {
      int64 n = 0;
      this.each ((item) => {
        if (block == null || block (item)) n++;
      });
      return n;
    }

    public virtual A reduce<A> (A initial, ReduceFunc<A, T> block) throws GLib.Error {
      A acc = initial;
      this.each ((item) => { acc = block (acc, item); });
      return acc;
    }
  }

  // Concrete Branch A base class for lean Ruby classes (and Enumerator<G> / Generator<G>)
  public class ObjectInstanceEnumerable<T> : ObjectInstance, Enumerable<T>, ObjectEnumerable<T> {
    public virtual void each (EachFunc<T> block) throws GLib.Error {
    }

    public virtual Gee.ArrayList<T> to_a () throws GLib.Error {
      var res = new Gee.ArrayList<T> ();
      this.each ((item) => { res.add (item); });
      return res;
    }

    public virtual Gee.ArrayList<U> map<U> (MapFunc<T, U> block) throws GLib.Error {
      var res = new Gee.ArrayList<U> ();
      this.each ((item) => { res.add (block (item)); });
      return res;
    }

    public virtual Gee.ArrayList<T> select (PredFunc<T> block) throws GLib.Error {
      var res = new Gee.ArrayList<T> ();
      this.each ((item) => { if (block (item)) res.add (item); });
      return res;
    }

    public virtual Gee.ArrayList<T> reject (PredFunc<T> block) throws GLib.Error {
      var res = new Gee.ArrayList<T> ();
      this.each ((item) => { if (!block (item)) res.add (item); });
      return res;
    }

    public virtual T? find (PredFunc<T> block) throws GLib.Error {
      T? found = null;
      bool matched = false;
      this.each ((item) => {
        if (!matched && block (item)) {
          found = item;
          matched = true;
        }
      });
      return found;
    }

    public virtual bool any (PredFunc<T>? block = null) throws GLib.Error {
      bool matched = false;
      this.each ((item) => {
        if (!matched && (block == null || block (item))) matched = true;
      });
      return matched;
    }

    public virtual bool all (PredFunc<T>? block = null) throws GLib.Error {
      bool ok = true;
      this.each ((item) => {
        if (ok && block != null && !block (item)) ok = false;
      });
      return ok;
    }

    public virtual int64 count (PredFunc<T>? block = null) throws GLib.Error {
      int64 n = 0;
      this.each ((item) => {
        if (block == null || block (item)) n++;
      });
      return n;
    }

    public virtual A reduce<A> (A initial, ReduceFunc<A, T> block) throws GLib.Error {
      A acc = initial;
      this.each ((item) => { acc = block (acc, item); });
      return acc;
    }
  }


    public delegate void EachWithIndexFunc<T> (T item, int64 index) throws GLib.Error;

  // Concrete Enumerator: supports Vala `foreach`, Gee.Iterator wrapping, Range iteration, and Generator<G> subclassing
  public class Enumerator<G> : ObjectInstanceEnumerable<G> {
    private Gee.Iterator<G>? _gee_iter = null;
    protected G _iter_val;

    public Enumerator () {
    }

    public Enumerator.from_gee (Gee.Iterator<G> iter) {
      _gee_iter = iter;
    }

    public static Enumerator<int64?> from_range (int64 start, int64 end, bool exclusive = false) {
      return new RangeEnumerator (start, end, exclusive);
    }

    public virtual Enumerator<G> iterator () {
      return this;
    }

    public virtual bool next () throws GLib.Error {
      if (_gee_iter != null && _gee_iter.next ()) {
        _iter_val = _gee_iter.get ();
        return true;
      }
      return false;
    }

    public virtual G get () {
      return _iter_val;
    }

    public override void each (EachFunc<G> block) throws GLib.Error {
      while (this.next ()) {
        block (this.get ());
      }
    }

    public virtual void with_index (EachWithIndexFunc<G> block) throws GLib.Error {
      int64 idx = 0;
      while (this.next ()) {
        block (this.get (), idx++);
      }
    }
  }

  public class RangeEnumerator : Enumerator<int64?> {
    private int64 _cur;
    private int64 _end;
    private bool _exclusive;
    private bool _started = false;

    public RangeEnumerator (int64 start, int64 end, bool exclusive) {
      _cur = start;
      _end = end;
      _exclusive = exclusive;
    }

    public override bool next () throws GLib.Error {
      if (_started) {
        _cur++;
      } else {
        _started = true;
      }
      bool ok = _exclusive ? (_cur < _end) : (_cur <= _end);
      if (ok) {
        _iter_val = _cur;
        return true;
      }
      return false;
    }
  }


  // =========================================================================
  // 3. Coroutine Generator<G> : Enumerator<G>
  // =========================================================================
  public delegate void GeneratorBody<G> (Generator<G> gen);

  public class Generator<G> : Enumerator<G> {
    private SourceFunc? _resume_cb = null;
    private G _current;
    private bool _has_value = false;
    private bool _done = false;
    private GLib.Error? _err = null;
    private GeneratorBody<G>? _body;

    public Generator (owned GeneratorBody<G> body) {
      _body = (owned) body;
    }

    public void fail (GLib.Error e) {
      _err = e;
    }

    public void finish () {
      _done = true;
    }

    public async void defer_value (G val) {
      _current = val;
      _has_value = true;
      _resume_cb = defer_value.callback;
yield;
}
public bool next_value (out G val) throws GLib.Error {
if (_err != null) throw _err;
if (_done) {
val = null;
return false;
}
if (_resume_cb == null && _body != null) {
var b = (owned) _body;
_body = null;
b (this);
} else if (_resume_cb != null) {
var cb = (owned) _resume_cb;
_resume_cb = null;
cb ();
}
if (_err != null) throw _err;
if (_has_value) {
_has_value = false;
val = _current;
return true;
}
_done = true;
val = null;
return false;
}
public override bool next () throws GLib.Error {
return next_value (out _iter_val);
}
public G? resume () throws GLib.Error {
G val;
return next_value (out val) ? val : null;
}
}
// =========================================================================
// 4. Thread.sleep & Non-Blocking sleep_async
// =========================================================================
public class Thread : ObjectInstance {
public static double sleep (double seconds) {
if (seconds > 0) {
GLib.Thread.usleep ((ulong) (seconds * 1000000.0));
}
return seconds;
}
}
public static async double sleep_async (double seconds) {
if (seconds > 0) {
uint ms = (uint) (seconds * 1000.0);
GLib.Timeout.add (ms, sleep_async.callback);
yield;
}
return seconds;
}
}
