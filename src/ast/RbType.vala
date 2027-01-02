namespace Ruby2Vala {
  public static int debug_level(int l=1) {
    return l;
  }

  public static void debug(int level, string domain="R2V", string msg, string two="") {
    if (level<=int.parse((Environment.get_variable("DEBUG") ?? "-1"))) stdout.printf(@"$domain - $msg", two);  //, ...);
  }

  public enum TypeKind {
    UNKNOWN,        // Not yet inferred (Pass 1 default)
    VOID,           // Methods that return nothing / nil-only procedures
    NIL,            // Explicit nil literal
    INT,            // int64
    CINT,           // int
    FLOAT,          // double
    BOOL,           // bool
    STRING,         // string
    ARRAY,          // Gee.ArrayList<T>
    HASH,           // Gee.HashMap<K, V>
    CLASS,          // User-defined class or GObject (e.g., User, GLib.File)
    DYNAMIC,         // Fallback wrapper: RbValue
    VALA_ARRAY,
    DELEGATE,
    RANGE,
    REGEX
  }

  public class RbType : Object {
    public TypeKind kind { get; set; }
    public string? class_name { get; set; }          // Used when kind == CLASS (e.g. "Person")
    public bool is_nullable { get; set; }            // Appends '?' in Vala (e.g. "string?")
    public Gee.ArrayList<RbType> type_args { get; private set; }     // <T> or <K, V>
    public bool is_unowned { get; set; default = false; }

    public RbType(TypeKind kind, string? class_name = null, bool is_nullable = false) {
      this.kind = kind;
      this.class_name = class_name;
      this.is_nullable = is_nullable;
      this.type_args = new Gee.ArrayList<RbType> ();
    }

    public RbType? element_type {
      owned get {
        return (type_args != null && type_args.size > 0) ? type_args.get(0) : null;
      }
    }


    // Convenience constructors
    public static RbType unknown () {
      return new RbType(TypeKind.UNKNOWN);
    }

    public static RbType dyn () {
      return new RbType(TypeKind.DYNAMIC);
    }

    public static RbType int64 () {
      return new RbType(TypeKind.INT);
    }

    public static RbType int_t () {
      return new RbType(TypeKind.CINT);
    }

    public static RbType string () {
      return new RbType(TypeKind.STRING);
    }

    public static RbType bool () {
      return new RbType(TypeKind.BOOL);
    }

    public static RbType vala_array_of (RbType elem_type) {
      var t = new RbType(TypeKind.VALA_ARRAY);
      t.type_args.add(elem_type);
      return t;
    }

    public RbType copy () {
      var c = new RbType(this.kind, this.class_name);
      c.is_nullable = this.is_nullable;
      c.is_unowned = this.is_unowned;

      foreach (var targ in this.type_args) {
        c.type_args.add(targ.copy());
      }
      return c;
    }

    public string to_generic_arg () {
      if (kind == TypeKind.INT) return "int64?";

      if (kind == TypeKind.CINT) return "int?";

      if (kind == TypeKind.FLOAT) return "double?";
      return to_vala_type();
    }

    public static RbType array_of (RbType elem_type) {
      var t = new RbType(TypeKind.ARRAY);
      t.type_args.add(elem_type);
      return t;
    }

    public static RbType hash_of (RbType key_type, RbType val_type) {
      var t = new RbType(TypeKind.HASH);
      t.type_args.add(key_type);
      t.type_args.add(val_type);
      return t;
    }

    // Core type unification for Pass 2 (e.g., unifying branch return types or array elements)
    public static RbType unify (RbType a, RbType b) {
       //if (a.kind == TypeKind.UNKNOWN) return b;
       //if (b.kind == TypeKind.UNKNOWN) return a;

      if (a.kind == TypeKind.UNKNOWN) return b.copy();
      if (b.kind == TypeKind.UNKNOWN) return a.copy();


      if (a.kind == TypeKind.DYNAMIC || b.kind == TypeKind.DYNAMIC) return RbType.dyn();

      // Unifying Type + nil -> Type?
 if (a.kind == TypeKind.NIL) {
   if (b.kind == TypeKind.NIL || b.kind == TypeKind.VOID) return new RbType(TypeKind.NIL);
   return b.as_nullable();
 }
 if (b.kind == TypeKind.NIL) {
   if (a.kind == TypeKind.NIL || a.kind == TypeKind.VOID) return new RbType(TypeKind.NIL);
   return a.as_nullable();
 }


      // Numeric widening: Int + Float -> Float
      if ((a.kind == TypeKind.INT && b.kind == TypeKind.FLOAT) ||
          (a.kind == TypeKind.FLOAT && b.kind == TypeKind.INT)) {
        return new RbType(TypeKind.FLOAT, null, a.is_nullable || b.is_nullable);
      }

      // Same concrete type -> mutate `a` in place to preserve shared type cells (Hash/Array type_args)
      if (a.kind == b.kind && a.class_name == b.class_name) {
        if (b.is_nullable) a.is_nullable = true;
        int min_args = int.min(a.type_args.size, b.type_args.size);

        for (int i = 0; i < min_args; i++) {
          a.type_args[i] = RbType.unify(a.type_args[i], b.type_args[i]);
        }

        for (int i = min_args; i < b.type_args.size; i++) {
          a.type_args.add(b.type_args[i]);
        }
        return a;
      }

      // Incompatible types (e.g., String and Int in same variable/array) -> Fallback to Dynamic!
      return RbType.dyn();
    }

    public RbType as_nullable () {
      var copy = new RbType(this.kind, this.class_name, true);
      copy.type_args.add_all(this.type_args);
      return copy;
    }

    // Emits valid Vala type syntax
    public string to_vala_type () {
      string base_str;
      switch (kind) {
      case TypeKind.VALA_ARRAY
        : var elem = type_args.size > 0 ? type_args.get(0).to_vala_type() : "RbValue";
        base_str = @"$elem[]";
        break;


      case TypeKind.VOID:    return "void";

      case TypeKind.NIL:     return "RbValue";           // Standalone nil defaults to dynamic wrapper

      case TypeKind.INT:     base_str = "int64"; break;

      case TypeKind.CINT:     base_str = "int"; break;

      case TypeKind.FLOAT:   base_str = "double"; break;

      case TypeKind.BOOL:    base_str = "bool"; break;

      case TypeKind.STRING:  base_str = "string"; break;

      case TypeKind.CLASS:   base_str = class_name ?? "GLib.Object"; break;

      case TypeKind.DYNAMIC: return "RbValue";           // RbValue inherently handles nil

      case TypeKind.REGEX:   return "GLib.Regex";
      case TypeKind.DELEGATE:
        var dname = class_name ?? "void";
        return is_nullable ? @"$dname?" : dname;


      case TypeKind.ARRAY:
        var elem = type_args.size > 0 ? type_args[0].to_generic_arg() : "RbValue";
        base_str = @"Gee.ArrayList<$elem>";
        break;

      case TypeKind.HASH:
        string k = (type_args.size > 0 && type_args.get(0).kind != TypeKind.UNKNOWN)
                   ? type_args.get(0).to_generic_arg()
                   : "string";
        string v = (type_args.size > 1 && type_args.get(1).kind != TypeKind.UNKNOWN)
                   ? type_args.get(1).to_generic_arg()
                   : "RubyRuntime.RbValue?";
        base_str = @"Gee.HashMap<$k,$v>";
        break;


      default:
        return "RbValue";             // Anything still UNKNOWN after Pass 2 becomes dynamic
      }

      if (is_nullable) base_str += "?";

      if (is_unowned) base_str = @"unowned $base_str";
      return base_str;
    }

  }
}
