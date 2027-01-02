namespace Ruby2Vala.Parser {
  public class ShellLowerer : NodeLowerer {
    construct {
      description = "Lowers `backticks` and %x{...} shell commands";

      lower_expr_node.connect((ref ctx) => {
        if (ctx.is_stopped) return;

        if (ctx.node.type == Prism.NodeType.X_STRING_NODE) {
          var raw = Prism.Bridge.string_unescaped(ctx.node)
                    .replace("\\", "\\\\")
                    .replace("\"", "\\\"")
                    .replace("\n", "\\n");
          var lit = new Ir.LiteralExpr(RbType.string(), @"\"$raw\"");
          ctx.stop_expr(new Ir.ShellExecExpr(lit));
          return;
        }

        if (ctx.node.type == Prism.NodeType.INTERPOLATED_X_STRING_NODE) {
          unowned Prism.NodeList? parts = Prism.Bridge.x_string_parts(ctx.node);

          if (parts != null) {
            var cmd = ctx.loader.lower_interp_parts(parts);
            ctx.stop_expr(new Ir.ShellExecExpr(cmd));
            return;
          }
        }
      });
    }
  }
}

namespace Ruby2Vala.Sema {
  public class ShellAndEnvCallInferer : CallInferer {
    construct {
      description = "Infers ENV[...] / ENV.keys / system(...)";

      infer.connect((ref ctx) => {
        if (ctx.is_stopped) return;
        var call = ctx.call;

        // 1. Kernel#system(cmd, *args) -> bool
        if (call.receiver == null && call.method_name == "system" && call.args.size >= 1) {
          if (ctx.analyzer.rescue_depth == 0 && ctx.analyzer.current_method != null) {
            ctx.analyzer.current_method.can_throw = true;
          }
          ctx.stop(RbType.bool());
          return;
        }


        // 2. ENV[...] / ENV.fetch / ENV[]= / ENV.delete / ENV.key? / ENV.keys
        // 2. `ENV["KEY"]` and `ENV["KEY"] = val`
        var recv = ctx.call.receiver;
        if (recv is Ir.VarRefExpr && ((Ir.VarRefExpr) recv).name == "ENV") {
          if (ctx.call.method_name == "[]" && ctx.call.args.size == 1) {
            ctx.stop(RbType.string().as_nullable());
            return;
          }
          if (ctx.call.method_name == "[]=" && ctx.call.args.size == 2) {
            ctx.stop(RbType.string());
            return;
          }
        


          if (call.method_name == "fetch" && call.args.size >= 1) {
            var st = RbType.string();
            st.is_nullable = (call.args.size == 1);
            ctx.stop(st);
            return;
          }

          if (call.method_name == "delete" && call.args.size == 1) {
            ctx.stop(new RbType(TypeKind.VOID));
            return;
          }

          if ((call.method_name == "key?" || call.method_name == "has_key?" || call.method_name == "include?") && call.args.size == 1) {
            ctx.stop(RbType.bool());
            return;
          }

          if (call.method_name == "keys" && call.args.size == 0) {
            ctx.stop(RbType.vala_array_of(RbType.string()));
            return;
          }
        }
      });
    }
  }
}

namespace Ruby2Vala.Codegen {
  public class ShellAndEnvCallEmitter : ValaEmitter.CallEmitter {
    construct {
      description = "Emits ENV -> GLib.Environment and system(...) -> Process.spawn_command_line_sync";

      self.connect((ref ctx) => {
        if (ctx.is_stopped) return ctx.emitted;

        if (ctx.call.method_name == "system" && ctx.call.args.size >= 1) {
          int id = ctx.emitter.temp_counter++;
          var out_v = @"_sys_out_$id";
          var err_v = @"_sys_err_$id";
          var st_v  = @"_sys_st_$id";
          var ok_v  = @"_sys_ok_$id";
          ctx.emitter.emit_pre_stmt(@"string $out_v; string $err_v; int $st_v;");

          if (ctx.call.args.size == 1) {
            var cmd = ctx.emitter.emit_as_string(ctx.call.args.get(0));
            ctx.emitter.emit_pre_stmt(@"bool $ok_v = GLib.Process.spawn_command_line_sync ($cmd, out $out_v, out $err_v, out $st_v);");
          } else {
            var argv_v = @"_sys_argv_$id";
            var arg_parts = new string[ctx.call.args.size];
            for (int i = 0; i < ctx.call.args.size; i++) {
              arg_parts[i] = ctx.emitter.emit_as_string(ctx.call.args.get(i));
            }
            ctx.emitter.emit_pre_stmt(@"string[] $argv_v = { $(string.joinv (", ", arg_parts)) };");
            ctx.emitter.emit_pre_stmt(@"bool $ok_v = GLib.Process.spawn_sync (null, $argv_v, null, GLib.SpawnFlags.SEARCH_PATH, null, out $out_v, out $err_v, out $st_v);");
          }

          ctx.emitter.emit_pre_stmt(@"RubyRuntime.last_status = (int64) (GLib.Process.if_exited ($st_v) ? GLib.Process.exit_status ($st_v) : $st_v);");

          return ctx.stop(@"($ok_v && $st_v == 0)");
        }
        return ctx.emitted;
      });
      
            receiver.connect((ref ctx) => {
        if (ctx.is_stopped) return ctx.emitted;
        var call = ctx.call;
        var emitter = ctx.emitter;

        // 2. `ENV["KEY"]` and `ENV["KEY"] = val`
        if (call.receiver is Ir.VarRefExpr && ((Ir.VarRefExpr) call.receiver).name == "ENV") {
          if (call.method_name == "[]" && call.args.size == 1) {
            var k = ctx.emitter.emit_expr(call.args.get(0));
            return ctx.stop(@"GLib.Environment.get_variable ($k)");
          }
          if (call.method_name == "[]=" && call.args.size == 2) {
            var k = ctx.emitter.emit_expr(call.args.get(0));
            var v = ctx.emitter.emit_expr(call.args.get(1));
            ctx.emitter.emit_pre_stmt(@"GLib.Environment.set_variable ($k, $v, true);");
            return ctx.stop(v);
          }

          if (call.method_name == "fetch" && call.args.size >= 1) {
            var k = emitter.emit_expr(call.args.get(0));

            if (call.args.size >= 2) {
              var def_v = emitter.emit_expr(call.args.get(1));
              return ctx.stop(@"(GLib.Environment.get_variable ($k) ?? $def_v)");
            }
            return ctx.stop(@"GLib.Environment.get_variable ($k)");
          }

          if (call.method_name == "delete" && call.args.size == 1) {
            var k = emitter.emit_expr(call.args.get(0));
            emitter.emit_pre_stmt(@"GLib.Environment.unset_variable ($k);");
            return ctx.stop("");
          }

          if ((call.method_name == "key?" || call.method_name == "has_key?" || call.method_name == "include?") && call.args.size == 1) {
            var k = emitter.emit_expr(call.args.get(0));
            return ctx.stop(@"(GLib.Environment.get_variable ($k) != null)");
          }

          if (call.method_name == "keys" && call.args.size == 0) {
            return ctx.stop("GLib.Environment.list_variables ()");
          }
        }
        return ctx.emitted;
      });


    }
  }
}

namespace Ruby2Vala {
  public class ShellAndEnvLanguageFeature : LanguageFeature {
    construct {
      description = "Backtick shell execution and ENV mappings";
      node_lowerer = new Parser.ShellLowerer();
      call_inferer = new Sema.ShellAndEnvCallInferer();
      call_emitter = new Codegen.ShellAndEnvCallEmitter();
    }

    internal override RbType? infer_expr (Sema.TypeAnalyzer ta, Ir.Expr expr, Sema.Scope scope) {
      if (expr is Ir.ShellExecExpr) {
        var sh = (Ir.ShellExecExpr) expr;
        ta.infer_expr(sh.cmd_expr, scope);

        if (ta.rescue_depth == 0 && ta.current_method != null) {
          ta.current_method.can_throw = true;
        }
        sh.inferred_type = RbType.string();
        return sh.inferred_type;
      }
      return null;
    }

    internal override string? emit_expr_unwrapped (Codegen.ValaEmitter emitter, Ir.Expr expr) {
      if (expr is Ir.ShellExecExpr) {
        var sh = (Ir.ShellExecExpr) expr;
        var cmd_code = emitter.emit_expr(sh.cmd_expr);
        var out_var = @"_sh_out_$(emitter.temp_counter++)";
        var err_var = @"_sh_err_$(emitter.temp_counter++)";
        var st_var  = @"_sh_st_$(emitter.temp_counter++)";
        emitter.emit_pre_stmt(@"string $out_var; string $err_var; int $st_var;");
        emitter.emit_pre_stmt(@"GLib.Process.spawn_command_line_sync ($cmd_code, out $out_var, out $err_var, out $st_var);");
        emitter.emit_pre_stmt(@"RubyRuntime.last_status = (int64) (GLib.Process.if_exited ($st_var) ? GLib.Process.exit_status ($st_var) : $st_var);");

        return out_var;

      }
      return null;
    }

  }
}
