namespace Ruby2Vala.Sema {
  public static string? operator_method_name (string op) {
    switch (op) {
    case "+":   return "_op_add";
    case "-":   return "_op_sub";
    case "*":   return "_op_mul";
    case "/":   return "_op_div";
    case "%":   return "_op_mod";
    case "<<":  return "_op_shl";
    case ">>":  return "_op_shr";
    case "<":   return "_op_lt";
    case "<=":  return "_op_le";
    case ">":   return "_op_gt";
    case ">=":  return "_op_ge";
    case "<=>": return "_op_cmp";
    case "-@":  return "_op_neg";
    case "+@":  return "_op_pos";
    case "|":  return "_op_bitor";
    case "&":  return "_op_bitand";
    case "^": return "_op_bitxor";
    default:    return null;
    }
  }
  
  
  public static string sanitize_rb_ident (string? name) {
    if (name==null) {
      return "";
    }
    
    if (name == "[]") return "get";
    if (name == "[]=") return "set";

    var op_fn = operator_method_name(name);
    if (op_fn != null) return op_fn;

    if (name == "==" || name == "!=" || name == "=~" || name == "!~") {
      return name;
    }

    if (name == "[]" || name == "[]=" || name == "<<" ||
        name == "==" || name == "!=" || name == "<=" || name == ">=" ||
        name == "<=>" || name == "=~" || name == "!~" ||
        name == "+" || name == "-" || name == "*" || name == "/" || name == "%") {
      return name;
    }

    if (name.has_suffix("?")) {
      var stem = name.substring(0, name.length - 1);
      //if (stem == "exist") stem="exists";
      Ruby2Vala.debug(Ruby2Vala.debug_level(), "R2V", @"sanitize: $name -> $stem\n");

      if (stem.has_prefix("is_") || stem.has_prefix("has_") ||
          stem.has_prefix("can_") || stem.has_prefix("should_") ||
          stem.has_prefix("valid_")) {
        return stem;
      }
      return @"is_$stem";
    }

    if (name.has_suffix("!")) {
      return @"$(name.substring (0, name.length - 1))_bang";
    }

    return name;
  }

  public class Scope : Object {
    public Scope? parent { get; private set; }
    private Gee.HashMap<string, RbType> locals = new Gee.HashMap<string, RbType> ();
    private Gee.HashSet<string> explicit_locals = new Gee.HashSet<string> ();
    private Gee.HashMap<string, Ir.AssignStmt> first_decls = new Gee.HashMap<string, Ir.AssignStmt> ();

    public Scope(Scope? parent = null) {
      this.parent = parent;
    }

    public bool has_local (string name) {
      if (locals.has_key(name))  return true;
      return parent != null ? parent.has_local (name) : false;

    }

    public RbType? lookup_local (string name) {
      if (locals.has_key(name))  return locals[name];
      return parent != null ? parent.lookup_local (name) : null;

    }

    public void record_first_decl (string name, Ir.AssignStmt stmt) {
      if (!first_decls.has_key(name)) {
        first_decls[name] = stmt;
      }
    }

    public void define_explicit (string name, RbType t) {
      explicit_locals.add(name);
      locals[name] = t;
    }

    public void define_or_unify (string name, RbType t) {
      if (explicit_locals.contains(name))  return;

      var cur = parent;
      while (cur != null) {
        if (cur.explicit_locals.contains(name))  return;

        if (cur.locals.has_key(name)) {
          var unified = RbType.unify(cur.locals[name], t);
          cur.locals[name] = unified;
          cur.sync_first_decl_type(name, unified);
          return;
        }
        cur = cur.parent;
      }

      if (locals.has_key(name)) {
        var unified = RbType.unify(locals[name], t);
        locals[name] = unified;
        sync_first_decl_type(name, unified);
      }
      else {
        locals[name] = t;
      }
    }

    private void sync_first_decl_type (string name, RbType unified) {
      if (!first_decls.has_key(name))  return;
      var decl = first_decls[name];

      if (decl.explicit_type == null &&
          decl.value.inferred_type.kind == TypeKind.NIL &&
          unified.kind != TypeKind.NIL &&
          unified.kind != TypeKind.UNKNOWN) {
        decl.explicit_type = unified.as_nullable();
      }
    }

    public void finalize_nil_locals () {
      var nil_keys = new Gee.ArrayList<string> ();

      foreach (var entry in locals.entries) {
        if (entry.value.kind == TypeKind.NIL) {
          nil_keys.add(entry.key);
        }
      }

      foreach (var key in nil_keys) {
        var dyn_nil = RbType.dyn().as_nullable();
        locals[key] = dyn_nil;
        sync_first_decl_type(key, dyn_nil);
      }
    }

  }


  public class ClassSymbol : Object {
    public Ir.ClassDecl decl { get; set; }
    public bool is_enum = false;
    public Gee.HashMap<string, Ir.FieldDecl> fields { get; default = new Gee.HashMap<string, Ir.FieldDecl> (); }
    public Gee.HashMap<string, Ir.PropertyDecl> properties { get; default = new Gee.HashMap<string, Ir.PropertyDecl> (); }
    public Gee.HashMap<string, Ir.MethodDecl> methods { get; default = new Gee.HashMap<string, Ir.MethodDecl> (); }
    public Gee.HashMap<string, Ir.MethodDecl> signals = new Gee.HashMap<string, Ir.MethodDecl> ();
    public bool is_interface {get; set; default = false;}
    public bool is_struct {get; set; default = false;}
    public Gee.HashMap<string, Ir.MethodDecl> static_methods { get; default = new Gee.HashMap<string, Ir.MethodDecl> (); }
    public string full_name {
      owned get {
        if (decl.namespace_name != null && decl.namespace_name.length > 0 && !decl.name.contains(".")) {
          return @"$(decl.namespace_name).$(decl.name)";
        }
        return decl.name;
      }
    }

    
    public ClassSymbol(Ir.ClassDecl decl) {
      this.decl         = decl;
      this.is_interface = decl.is_interface;
      this.is_struct    = decl.is_struct;
      this.is_enum      = decl.is_enum;
    }

    // Unifies @ivar assignments across initialize and other methods
    public void record_ivar (string ruby_name, RbType type, bool is_static = false) {
      var vala_name = is_static ? ruby_name.replace("@@", "_s_") : ruby_name.replace("@", "_");
      if (is_struct && !is_static) {
        var raw_name = ruby_name.substring(1);
        if (properties.has_key(raw_name)) {
          properties[raw_name].rb_type = RbType.unify(properties[raw_name].rb_type, type);
          return;
        }
      }

      if (fields.has_key(vala_name)) {
        fields[vala_name].rb_type = RbType.unify(fields[vala_name].rb_type, type);
      }
      else {
        var f = new Ir.FieldDecl();
        f.name = vala_name;
        f.is_static = is_static;
        f.rb_type = type;
        fields[vala_name] = f;
        decl.fields.add(f);
      }
    }

  }

  public class SymbolTable : Object {

    public Gee.HashMap<string, Ir.MethodDecl> delegates = new Gee.HashMap<string, Ir.MethodDecl> ();
    public Gee.HashMap<string, ClassSymbol> classes { get; default = new Gee.HashMap<string, ClassSymbol> (); }
    public Gee.HashMap<string, Ir.MethodDecl> global_methods { get; default = new Gee.HashMap<string, Ir.MethodDecl> (); }
  }
}
