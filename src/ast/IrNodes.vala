namespace Ruby2Vala.Ir {

  public class Node : Object {
    public string? source_file { get; set; default = null; }

    public int line { get; set; }
    public virtual string emit() {
      return "";
    }

    public virtual RbType infer() {
      return RbType.unknown();
    }

    public virtual void lower() {
    }

    public virtual string safe_name() {
      return "";
    }

  }

  // --- Top-Level & Declarations ---

  public class Program : Node {
    public Gee.ArrayList<string> loaded_files = new Gee.ArrayList<string> ();
    
    public Gee.ArrayList<ClassDecl> classes { get; set; default = new Gee.ArrayList<ClassDecl> (); }
    public Gee.ArrayList<MethodDecl> top_level_methods { get; set;default = new Gee.ArrayList<MethodDecl> (); }
    public Gee.ArrayList<Stmt> main_stmts { get; default = new Gee.ArrayList<Stmt> (); }
    // Add to Ir.Program:
    public Gee.ArrayList<string> packages { get; default = new Gee.ArrayList<string> (); }
    public Gee.ArrayList<string> requires { get; default = new Gee.ArrayList<string> (); }
    public bool is_entry_file { get; set; default = true; }
    public Gee.ArrayList<string> top_level_inline_vala { get; default = new Gee.ArrayList<string> (); }
    public Gee.ArrayList<string> shared_libs { get; default = new Gee.ArrayList<string> (); }
    public string file_path {get;set; default="<eval>";}
   
    /*public mutate_top_level_methods() {
    
    }*/

  }

  // New Expression Nodes:
  public class ArrayExpr : Expr {
    public Gee.ArrayList<Expr> elements { get; default = new Gee.ArrayList<Expr> (); }
  }

  public class HashEntry : Object {
    public Expr key { get; set; }
    public Expr value { get; set; }
  }

  public class HashExpr : Expr {
    public Gee.ArrayList<HashEntry> entries { get; default = new Gee.ArrayList<HashEntry> (); }
  }

  public class BinaryExpr : Expr {
    public string op { get; set; }         // "+", "-", "*", "/", "==", "!=", "<", ">", "<=", ">=", "<=>"
    public Expr left { get; set; }
    public Expr right { get; set; }
    public Ir.MethodDecl? resolved_method { get; set; default = null; }
  }


  public class NextStmt : Stmt {
    public Expr? value { get; set; }
  }

  public class BreakStmt : Stmt {
    public Expr? value { get; set; }
  }

  public class InlineValaExpr : Expr {
    public string raw_vala { get; set; }
    public InlineValaExpr(string raw_vala) {
      this.raw_vala = raw_vala;
      this.inferred_type = RbType.unknown();
    }

  }


  public class ClassDecl : Node {
    public string name { get; set; }
    public string? super_class { get; set; }
   // public bool is_interface { get; set; default = false; }
    public bool is_struct { get; set; default = false; }
    public Ir.Block? instance_construct_block { get; set; default = null; }
    public Ir.Block? class_construct_block { get; set; default = null; }
    public Ir.Block? static_construct_block { get; set; default = null; }

    public bool is_gobject { get; set; }     // Triggered by # @gobject or attr_accessor
    public Gee.ArrayList<FieldDecl> fields { get; default = new Gee.ArrayList<FieldDecl> (); }
    public Gee.ArrayList<PropertyDecl> properties { get; default = new Gee.ArrayList<PropertyDecl> (); }
    public Gee.ArrayList<MethodDecl> methods { get; default = new Gee.ArrayList<MethodDecl> (); }
    public bool is_external { get; set; }
    public Gee.ArrayList<string> inline_vala_blocks { get; default = new Gee.ArrayList<string> (); }
    public bool is_interface { get; set; default = false; }
    public Gee.ArrayList<string> interfaces { get; default = new Gee.ArrayList<string> (); }
    public string? namespace_name { get; set; }
    public Gee.ArrayList<string> generic_params { get; default = new Gee.ArrayList<string> (); }
    public Gee.ArrayList<ConstAssignStmt> constants { get; default = new Gee.ArrayList<ConstAssignStmt> (); }
    public bool is_enum { get; set; default = false; }

  }

  public class FieldDecl : Node {
    public string name { get; set; }          // e.g. "_count" or "@@total"
    public bool is_static { get; set; }       // true for @@class_vars
    public RbType rb_type { get; set; }
    public Expr? default_value { get; set; default = null; }
  }


  public class PropertyDecl : Node {
    public string name { get; set; }          // From attr_reader / attr_writer / attr_accessor
    public RbType rb_type { get; set; }
    public bool has_getter { get; set; }
    public bool has_setter { get; set; }
  }


  public enum ParamDirection {
    IN,
    OUT,
    REF;
    
    public string to_string() {
      if(this == IN) return "";
      if(this == OUT) return "out ";
      if(this == REF) return "ref ";
      return "";
    }
  }

  public class StructInitExpr : Expr {
    public string struct_name { get; set; }
    public Gee.HashMap<string, Expr> field_values { get; default = new Gee.HashMap<string, Expr> (); }

    public StructInitExpr (string struct_name) {
      this.struct_name = struct_name;
      this.inferred_type = new RbType (TypeKind.CLASS, struct_name);
    }
  }


  public class ParamDecl : Node {
    public string name { get; set; }
    public RbType rb_type { get; set; }
    public bool is_explicit { get; set; }
    public ParamDirection direction { get; set; default = ParamDirection.IN; }
    public Expr? default_value { get; set; }
    public string? expected_vala_type { get; set; }
    public bool is_rest {get; set; default=false;}
    public bool is_keyword { get; set; default = false; }
    public bool is_keyword_rest { get; set; default = false; }

  }

  public class KeywordArgExpr : Expr {
    public string key { get; set; }
    public Expr value { get; set; }
    public KeywordArgExpr(string key, Expr value) {
      this.key = key;
      this.value = value;
    }

  }

  public class AssocSplatExpr : Expr {
    public Expr? expr { get; set; }
    public AssocSplatExpr(Expr? expr = null) {
      this.expr = expr;
    }

  }

  public class ShellExecExpr : Expr {
    public Expr cmd_expr { get; set; }
    public ShellExecExpr(Expr cmd_expr) {
      this.cmd_expr = cmd_expr;
      this.inferred_type = RbType.string();
    }

  }
  
  public class AwaitExpr : Expr {
    public Expr target { get; set; }   // CallExpr (e.g., `file.load_contents_async(...)` or `method(:async1).call(...)`)
  }
    

  public class DeferExpr : Expr {
    public Expr? target { get; set; }   // null for bare `defer`, or CallExpr for `defer bar(...)`
  }

  public class MethodDecl : Node {
    public bool has_varargs { get; set; default = false; }
    public bool is_abstract { get; set; default = false; }
    public bool is_property_accessor { get; set; default = false; }
    public bool is_setter { get; set; default = false; }
    public Gee.ArrayList<string> throws_types { get; set; default = new Gee.ArrayList<string> (); }
    public Gee.ArrayList<RbType> yield_params { get; set; default = new Gee.ArrayList<RbType>(); }
    public RbType? yield_return_type { get; set; default = null; }
    public bool is_async { get; set; default = false; }
    public string? namespace_name { get; set; }
    private string? _emit_name = null;
    public string? emit_name { owned get {return escape_vala_ident(_emit_name ?? name);} set {this._emit_name = value;} }
    public Gee.ArrayList<string> generic_params { get; default = new Gee.ArrayList<string> (); }
    public string name {get; set;}
    public string sane_name {
      owned get {
        return Sema.sanitize_rb_ident(name);
      }
    }
    
    public bool is_static { get; set; }          // def self.foo
    public bool is_constructor { get; set; }     // def initialize
    public bool return_explicit { get; set; }    // True if # @return was provided
    public RbType return_type { get; set; }
    public Gee.ArrayList<ParamDecl> params { get; default = new Gee.ArrayList<ParamDecl> (); }
    public Block body { get; set; }
    public bool is_virtual { get; set; }
    public bool is_override { get; set; }
    public bool is_new_slot { get; set; }
    public bool is_external { get; set; }     // True for `# @method` declarations (no stub emitted)
    public bool is_signal { get; set; }
    public bool is_delegate { get; set; }
    public string? delegate_type_name { get; set; }
    public string? block_param_name { get; set; }
    public string? declaring_class { get; set; }
    public string? expected_vala_type { get; set; }
    public bool can_throw { get; set; default = false; }

  }

  // --- Statements & Blocks ---

  public abstract class Stmt : Node {
    //public int line { get; set; default = 0; }

  }

  public class Block : Node {
    public Gee.ArrayList<Stmt> statements { get; default = new Gee.ArrayList<Stmt> (); }
    // In Ruby, the last expression in a block is its implicit return value
    public RbType evaluated_type { get; set; }
  }

  public class ExprStmt : Stmt {
    public Expr expr { get; set; }
    public bool is_implicit_return { get; set; }     // Marked by Pass 2 on tail expressions
  }

  public class AssignStmt : Stmt {
    public string target_name { get; set; }
    public AssignTargetKind target_kind { get; set; }     // LOCAL, IVAR, CVAR
    public bool is_first_declaration { get; set; }        // Emits `var x = ...` vs `x = ...`
    public RbType? explicit_type { get; set; }            // From # @type [String]
    public Expr value { get; set; }
  }

  public class ConstAssignStmt : Stmt {
    public string name { get; set; }
    public RbType? explicit_type { get; set; }
    public Expr value { get; set; }
  }

  public class InlineAssignExpr : Expr {
    public string target_name { get; set; }
    public AssignTargetKind target_kind { get; set; }
    public bool is_first_declaration { get; set; }
    public Expr value { get; set; }
  }


  public enum AssignTargetKind { LOCAL, IVAR, CVAR }

  public class IfStmt : Stmt {
    public Expr condition { get; set; }
    public Block then_block { get; set; }
    public Block? else_block { get; set; }
  }

  // --- Expressions ---

  public abstract class Expr : Node {
    public bool is_out_discard = false;
    public RbType inferred_type { get; set; }
    // Set by Pass 2 when parent context expects a specific type (triggers cast or boxing)
    public RbType? cast_to { get; set; }
    public int line { get; set; default = 0; }

    public ParamDirection pass_direction { get; set; default = ParamDirection.IN; }
    public RbType? expected_param_type { get; set; }
    
  }

  public class LiteralExpr : Expr {
    public string raw_value { get; set; }
    public bool is_symbol = false;
    public LiteralExpr(RbType type, string raw_value) {
      this.inferred_type = type;
      this.raw_value = raw_value;
    }

  }

  public class VarRefExpr : Expr {
    public string name { get; set; }
    public AssignTargetKind kind { get; set; }
  }

  public class CallExpr : Expr {
    public Expr? receiver { get; set; }     // null for implicit self / Kernel (puts, p, open)
    public string method_name { get; set; }
    public bool is_statement { get; set; default = false; }

    public MethodDecl resolved_method {get; set;}
    public string? block_rest_param { get; set; default = null; }
    public Gee.ArrayList<string> call_type_args { get; set; default = new Gee.ArrayList<string> (); }

    public string sane_method_name {
      owned get {
        //stdout.printf(@"MN: 4 $(Sema.sanitize_rb_ident(method_name));)\n");
        return Sema.sanitize_rb_ident(method_name);
      }
    }
    public bool has_splat {
      get {
        foreach (var a in args) {
          if (a is SplatExpr) return true;
        }
        return false;
      }
    }

    public Gee.ArrayList<Expr> args { get; default = new Gee.ArrayList<Expr> (); }
    public Block? iterator_block { get; set; }     // For .each { |x| ... } or .map { |x| ... }
    public Gee.ArrayList<string> block_params { get; default = new Gee.ArrayList<string> (); }
    public bool is_property_access { get; set; }
    public bool can_throw { get; set; default = false; }
  }

  public class SuperExpr : Expr {
    public string? named_ctor_name { get; set; default = null; }
    public bool is_forwarding { get; set; }     // true for bare `super`, false for `super(a, b)`
    public Gee.ArrayList<Expr> args { get; default = new Gee.ArrayList<Expr> (); }
    public Gee.HashMap<string, Ir.Expr> named_args {get; set; default = new Gee.HashMap<string, Ir.Expr>();}
    public bool use_gobject_construct {get; set; default=false;}
  }

  public class CompoundAssignExpr : Expr {
    public AssignTargetKind target_kind { get; set; }
    public string target_name { get; set; }
    public string op { get; set; }     // e.g., "+", "-", "*", "/"
    public Expr value { get; set; }
  }

  public class SplatExpr : Expr {
    public Expr? expr { get; set; }
    public SplatExpr(Expr? expr = null) {
      this.expr = expr;
    }

  }



  public class ReturnStmt : Stmt {
    public Expr? value { get; set; }     // null for bare `return`
  }

  public class OrAssignExpr : Expr {
    public AssignTargetKind target_kind { get; set; }
    public string target_name { get; set; }
    public Expr value { get; set; }
  }

  public class NotExpr : Expr {
    public Expr inner { get; set; }
  }

  // Method(:name) or obj.method(:name) -> Vala method group reference (`this.name`, `obj.name`)
  public class MethodRefExpr : Expr {
    public Expr? receiver { get; set; }
    public bool is_super { get; set; default = false; }
    private string? _method_name = "";
    public string? method_name {
      get {
        if (_method_name==null) return "";
        Ruby2Vala.debug(Ruby2Vala.debug_level(), "R2V", @"MethodRefExpr get_method_name: $_method_name\n");
        return _method_name;
      }
      set {
        Ruby2Vala.debug(Ruby2Vala.debug_level(), "R2V", @"MethodRefExpr set_method_name: - $value\n");
        this._method_name = Sema.sanitize_rb_ident(value);
      }
    }
    public MethodDecl? resolved_method { get; set; }
  }

  // ->(x) { ... } or proc { |x| ... } -> Vala closure `(x) => { ... }`
  public class LambdaExpr : Expr {
    public Gee.ArrayList<ParamDecl> params { get; default = new Gee.ArrayList<ParamDecl> (); }
    public Block body { get; set; }
    public RbType return_type { get; set; default = RbType.unknown(); }
    public Object? captured_scope { get; set; }
  }


  // yield(a, b) -> invokes the enclosing method's `&block` delegate parameter
  public class YieldExpr : Expr {
    public Gee.ArrayList<Expr> args { get; default = new Gee.ArrayList<Expr> (); }
  }


  public class InlineValaStmt : Stmt {
    public string raw_vala { get; set; }
    public InlineValaStmt(string raw_vala) {
      this.raw_vala = raw_vala;
    }

  }

  public class InterpolatedStringExpr : Expr {
    public Gee.ArrayList<Expr> parts { get; default = new Gee.ArrayList<Expr> (); }
  }

  public class WhileStmt : Stmt {
    public Expr condition { get; set; }
    public Block body { get; set; }
  }

  public class CaseBranch : Object {
    public Gee.ArrayList<Expr> matches { get; default = new Gee.ArrayList<Expr> (); }
    public Block body { get; set; }
  }

  public class InterpRegexExpr : Expr {
    public Expr pattern_expr { get; set; }     // Ir.InterpStringExpr (or String literal)
    public uint32 flags { get; set; }
  }


  public class RegexExpr : Expr {
    public string pattern { get; set; }
    public uint32 flags { get; set; }
  }

  public class GlobalRefExpr : Expr {
    public string name { get; set; }     // "$$", "$1", "$&", "$~"
  }


  public class TernaryExpr : Expr {
    public Expr cond { get; set; }
    public Expr true_expr { get; set; }
    public Expr false_expr { get; set; }
  }

  public class CaseStmt : Stmt {
    public Expr? subject { get; set; }
    public Gee.ArrayList<CaseBranch> branches { get; default = new Gee.ArrayList<CaseBranch> (); }
    public Block? else_block { get; set; }
  }

  public class RangeExpr : Expr {
    public Expr start_expr { get; set; }
    public Expr end_expr { get; set; }
    public bool is_exclusive { get; set; }
  }

  public class ForStmt : Stmt {
    public string var_name { get; set; }
    public Expr collection { get; set; }
    public Block body { get; set; }
    public RbType elem_type { get; set; }
  }

  // support exceptions
  public class RescueClause : Object {
    public Gee.ArrayList<string> exception_types { get; set; default = new Gee.ArrayList<string> (); }
    public string? var_name { get; set; }
    public Block body { get; set; }
  }

  public class BeginRescueStmt : Stmt {
    public Block try_block { get; set; }
    public Gee.ArrayList<RescueClause> rescues { get; set; default = new Gee.ArrayList<RescueClause> (); }
    public Block? ensure_block { get; set; }
    public bool has_retry { get; set; default = false; }
  }

  public class RescueModifierExpr : Expr {
    public Expr expr { get; set; }
    public Expr fallback { get; set; }
  }

  public class RaiseStmt : Stmt {
    public string? error_domain { get; set; }     // e.g. "RubyError.RUNTIME" or "GLib.FileError.NOENT"
    public Expr? message_expr { get; set; }
  }

  public class RetryStmt : Stmt {}



}

