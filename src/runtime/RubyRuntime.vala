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

}
