namespace Ruby2Vala {
  namespace Sema {
    public class FileTestCallInferer : CallInferer {
      construct {
        description = "Infers FileTest / File.exist? / file? / directory? / symlink? / FileUtils";

        infer.connect((ref ctx) => {
          if (ctx.is_stopped || !(ctx.call.receiver is Ir.VarRefExpr)) return;
          var recv_name = ((Ir.VarRefExpr) ctx.call.receiver).name;
          var m = ctx.call.method_name;

          if (m == "size") {
            ctx.stop(RbType.int64());
            return;
          }


          if ((recv_name == "FileTest" || recv_name == "File") && ctx.call.args.size == 1) {
            if (m == "exist?" || m == "exists?" || m == "file?" ||
                m == "directory?" || m == "symlink?" || m == "executable?") {
              ctx.stop(RbType.bool());
              return;
            }
          }

          if (recv_name == "FileUtils" && ctx.call.args.size == 1) {
            if (m == "mkdir_p" || m == "rm" || m == "rm_f" || m == "rmdir") {
              ctx.stop(RbType.int64());
              return;
            }
          }
        });
      }
    }
  }

  namespace Codegen {
    public class FileTestCallEmitter : ValaEmitter.CallEmitter {
      construct {
        description = "Inlines FileTest / File.exist? / FileUtils to GLib.FileUtils & DirUtils";

        receiver.connect((ref ctx) => {
          if (ctx.is_stopped || ctx.call.args.size != 1) return ctx.emitted;
          if (!(ctx.call.receiver is Ir.VarRefExpr)) return ctx.emitted;
          var recv_name = ((Ir.VarRefExpr) ctx.call.receiver).name;

          var m = ctx.call.method_name;
          var p = ctx.emitter.emit_expr(ctx.call.args.get(0));

          if (recv_name == "FileTest" || recv_name == "File") {
            if (m == "size") return ctx.stop(@"RubyRuntime.file_size ($p)");

            
            if (m == "exist?" || m == "exists?") return ctx.stop(@"GLib.FileUtils.test ($p, GLib.FileTest.EXISTS)");

            if (m == "file?")      return ctx.stop(@"GLib.FileUtils.test ($p, GLib.FileTest.IS_REGULAR)");

            if (m == "directory?") return ctx.stop(@"GLib.FileUtils.test ($p, GLib.FileTest.IS_DIR)");

            if (m == "symlink?")   return ctx.stop(@"GLib.FileUtils.test ($p, GLib.FileTest.IS_SYMLINK)");

            if (m == "executable?") return ctx.stop(@"GLib.FileUtils.test ($p, GLib.FileTest.IS_EXECUTABLE)");
          }

         if (recv_name == "FileUtils") {
            if (m == "mkdir_p") return ctx.stop(@"GLib.DirUtils.create_with_parents ($p, 0x1ff)");

            if (m == "rm" || m == "rm_f") return ctx.stop(@"GLib.FileUtils.unlink ($p)");

            if (m == "rmdir")   return ctx.stop(@"GLib.DirUtils.remove ($p)");
          }
          return ctx.emitted;
        });
      }
    }
  }

  public class FileTestLanguageFeature : LanguageFeature {
    construct {
      description = "Zero-overhead inline FileTest & FileUtils primitives";
      call_inferer = new Sema.FileTestCallInferer();
      call_emitter = new Codegen.FileTestCallEmitter();
    }
  }
}
