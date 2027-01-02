namespace Ruby2Vala {
  public class LanguageFeature : Object {
    public Codegen.ValaEmitter.CallEmitter call_emitter {
      get; construct set;
    }

    public Parser.NodeLowerer node_lowerer {
      get; construct set;
    }

    public Sema.CallInferer call_inferer {
      get; construct set;
    }

    public string description = "";

    public static GLib.GenericArray<LanguageFeature> features = new GLib.GenericArray<LanguageFeature>();

    construct {
      features.add(this);
    }

    internal virtual RbType? infer_expr(Sema.TypeAnalyzer ta, Ir.Expr expr, Sema.Scope scope) {
      return null;
    }

    internal virtual string? emit_expr_unwrapped(Codegen.ValaEmitter e, Ir.Expr expr) {
      return null;
    }

  }


  namespace Sema {
    public class MatchInfoCallInferer : CallInferer {
      construct {
        description = "Infers MatchInfo#[] ($~[0], $~[:name]) and Regexp.new / Regexp.compile";

        infer.connect((ref ctx) => {
          if (ctx.is_stopped || ctx.recv_type == null) return;

          // 1. `$~[0]` or `$~[:name]` / `$~["name"]` -> `string?`
          if (ctx.recv_type.kind == TypeKind.CLASS &&
              ctx.recv_type.class_name == "GLib.MatchInfo" &&
              ctx.call.method_name == "[]" && ctx.call.args.size == 1) {
            var st = RbType.string();
            st.is_nullable = true;
            ctx.stop(st);
            return;
          }

          // 2. `Regexp.new(pat)` / `Regexp.compile(pat)` -> `GLib.Regex`
          if (ctx.call.receiver is Ir.VarRefExpr &&
              ((Ir.VarRefExpr) ctx.call.receiver).name == "Regexp" &&
              (ctx.call.method_name == "new" || ctx.call.method_name == "compile") &&
              ctx.call.args.size >= 1) {
            ctx.stop(new RbType(TypeKind.REGEX));
          }

          // 3. `rx.match(str)` -> `GLib.Regex.match(str)` returns `bool`
          if (ctx.recv_type.kind == TypeKind.REGEX &&
              (ctx.call.method_name == "match" || ctx.call.method_name == "match?") &&
              ctx.call.args.size >= 1) {
            ctx.stop(RbType.bool());
            return;
          }
        });
      }
    }
  }

  namespace Codegen {
    public class MatchInfoCallEmitter : ValaEmitter.CallEmitter {
      construct {
        description = "Emits MatchInfo#[] -> fetch/fetch_named and Regexp.new -> new GLib.Regex";

        receiver.connect((ref ctx) => {
          if (ctx.is_stopped) return ctx.emitted;

          // 1. `$~[0]` -> `_match_0.fetch ((int) 0)` | `$~[:foo]` -> `_match_0.fetch_named ("foo")`
          if (ctx.receiver != null &&
              ctx.receiver.inferred_type.kind == TypeKind.CLASS &&
              ctx.receiver.inferred_type.class_name == "GLib.MatchInfo" &&
              ctx.call.method_name == "[]" && ctx.call.args.size == 1) {
            var arg = ctx.call.args.get(0);
            var arg_code = ctx.emitter.emit_expr(arg);

            if (arg.inferred_type.kind == TypeKind.STRING) {
              return ctx.stop(@"$(ctx.rcode).fetch_named ($arg_code)");
            }
            return ctx.stop(@"$(ctx.rcode).fetch ((int) ($arg_code))");
          }

          // 2. `Regexp.new(pat)` / `Regexp.compile(pat)` -> `new GLib.Regex (pat, 0)`
          if (ctx.rcode == "Regexp" &&
              (ctx.call.method_name == "new" || ctx.call.method_name == "compile") &&
              ctx.call.args.size >= 1) {
            var pat = ctx.emitter.emit_expr(ctx.call.args.get(0));
            return ctx.stop(@"new GLib.Regex ($pat, 0)");
          }

          // 3. bind out _match_N
          if (ctx.rkind == TypeKind.REGEX &&
              (ctx.call.method_name == "match" || ctx.call.method_name == "match?") &&
              ctx.call.args.size >= 1) {
            var str_code = ctx.emitter.emit_expr(ctx.call.args.get(0));
            var mvar = @"_match_$(ctx.emitter.match_counter++)";
            ctx.emitter.current_match_var = mvar;
            ctx.emitter.emit_pre_stmt(@"GLib.MatchInfo $mvar;");
            return ctx.stop(@"$(ctx.rcode).match ($str_code, 0, out $mvar)");
          }


          return ctx.emitted;
        });
      }
    }
  }


  public class RegexLanguageFeature : LanguageFeature {
    construct {
      description = "Regex syntax and idioms";

      node_lowerer = new Parser.RegexAndGlobalsLowerer();
      call_inferer = new Sema.MatchInfoCallInferer();
      call_emitter = new Codegen.MatchInfoCallEmitter();
    }

    internal override RbType? infer_expr(Sema.TypeAnalyzer ta, Ir.Expr expr, Sema.Scope scope) {
      // Regex
      if (expr is Ir.RegexExpr) {
        expr.inferred_type = new RbType(TypeKind.REGEX);
        return expr.inferred_type;
      }

      if (expr is Ir.InterpRegexExpr) {
        var irx = (Ir.InterpRegexExpr) expr;
        ta.infer_expr(irx.pattern_expr, scope);
        irx.inferred_type = new RbType(TypeKind.REGEX);
        return irx.inferred_type;
      }


      if (expr is Ir.BinaryExpr) {
        var bin = (Ir.BinaryExpr) expr;

        if (bin.op == "=~" || bin.op == "!~") {
          ta.infer_expr(bin.left, scope);
          ta.infer_expr(bin.right, scope);
          bin.inferred_type = (bin.op == "=~") ? RbType.int64().as_nullable() : RbType.bool();
          return bin.inferred_type;
        }
      }


      if (expr is Ir.GlobalRefExpr) {
        var g = (Ir.GlobalRefExpr) expr;

        if (g.name == "$~") {
          var mt = new RbType(TypeKind.CLASS, "GLib.MatchInfo");
          mt.is_nullable = true;
          g.inferred_type = mt;
          return g.inferred_type;
        }

        if (g.name == "$&" || (g.name.has_prefix("$") && g.name.length == 2 && g.name[1].isdigit())) {
          var st = RbType.string();
          st.is_nullable = true;
          g.inferred_type = st;
          return g.inferred_type;
        }
        return null;
      }

      return null;
    }

    internal override string? emit_expr_unwrapped(Codegen.ValaEmitter e, Ir.Expr expr) {
      if (expr is Ir.RegexExpr) {
        var rx = (Ir.RegexExpr) expr;
        var escaped = rx.pattern.replace("\\", "\\\\").replace("\"", "\\\"");
        // Prism PM_REGULAR_EXPRESSION_FLAGS_IGNORE_CASE == 1
        string cflags = ((rx.flags & 1) != 0) ? "GLib.RegexCompileFlags.CASELESS" : "0";
        return @"new GLib.Regex (\"$escaped\", $cflags)";
      }

      if (expr is Ir.InterpRegexExpr) {
        var irx = (Ir.InterpRegexExpr) expr;
        string cflags = ((irx.flags & 1) != 0) ? "GLib.RegexCompileFlags.CASELESS" : "0";
        return @"new GLib.Regex ($(e.emit_expr (irx.pattern_expr)), $cflags)";
      }


      if (expr is Ir.GlobalRefExpr) {
        var g = (Ir.GlobalRefExpr) expr;

        if (g.name == "$~") return e.current_match_var ?? "null";

        if (g.name == "$&") return e.current_match_var != null ? @"$(e.current_match_var).fetch (0)" : "null";

        if (g.name.has_prefix("$") && g.name.length > 1) {
          var idx = g.name.substring(1);
          return e.current_match_var != null ? @"$(e.current_match_var).fetch ($idx)" : "null";
        }
      }

      if (expr is Ir.BinaryExpr) {
        var bin = (Ir.BinaryExpr) expr;

        if (bin.op == "=~" || bin.op == "!~") {
          var mvar = @"_match_$(e.match_counter++)";
          e.current_match_var = mvar;
          e.emit_pre_stmt(@"GLib.MatchInfo $mvar;");
          bool left_is_rx = (bin.left.inferred_type.kind == TypeKind.REGEX);
          var rx_code = e.emit_expr(left_is_rx ? bin.left : bin.right);
          var str_code = e.emit_expr(left_is_rx ? bin.right : bin.left);
          if (bin.op == "!~") {
            return @"(!$rx_code.match ($str_code, 0, out $mvar))";
          }
          return @"RubyRuntime.regex_match_index ($rx_code, $str_code, out $mvar)";
        }
      }



      return null;
    }

  }

  public class ProcessLanguageFeature : LanguageFeature {
    construct {
      description = "Process.pid and such";

      call_emitter = new Codegen.ProcessCallEmitter();
      call_inferer = new Sema.ProcessCallInferer();
    }

    // $$ $?
    internal override RbType? infer_expr(Sema.TypeAnalyzer ta, Ir.Expr expr, Sema.Scope scope) {
      if (expr is Ir.GlobalRefExpr) {
        var g = (Ir.GlobalRefExpr) expr;

        if (g.name == "$$") {
          ta.ensure_package("posix");
          g.inferred_type = RbType.int64();
          return g.inferred_type;
        }
        if (g.name == "$?") {
          g.inferred_type = RbType.int64();
          return g.inferred_type;
        }
        return null;
      }
      return null;
    }
    
    // $$ $?
    internal override string? emit_expr_unwrapped(Codegen.ValaEmitter emitter, Ir.Expr expr) {
      if (expr is Ir.GlobalRefExpr) {
        var g = (Ir.GlobalRefExpr) expr;

        if (g.name == "$$") return "((int64) Posix.getpid ())";
        if (g.name == "$?") return "RubyRuntime.last_status";
      }
      return null;
    }


  }


  public class HashLanguageFeature : LanguageFeature {
    construct {
      description = "Hash idioms";

      //node_lowerer = new Parser.Lowerer();
      call_emitter = new Codegen.HashOperationCallEmitter();
      call_inferer = new Sema.HashCallInferer();
    }
  }
}
