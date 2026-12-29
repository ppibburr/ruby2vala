namespace Ruby2Vala {
  internal static RbType? resolve_cast_target_type (Ir.Expr? recv, Sema.SymbolTable symtab, string? current_ns = null) {
    // Support parameterized generic cast targets: `Gee::List[String] >> x`, `Array[Integer] >> x`, `Box[String].as?(x)`
    if (recv is Ir.CallExpr) {
      var call = (Ir.CallExpr) recv;
      if (call.method_name == "[]" && call.args.size >= 1 && call.receiver is Ir.VarRefExpr) {
        var base_t = resolve_cast_target_type(call.receiver, symtab, current_ns);
        string? base_name = null;
        if (base_t != null && base_t.kind == TypeKind.CLASS && base_t.class_name != null) {
          base_name = base_t.class_name;
        } else {
          var raw_base = ((Ir.VarRefExpr) call.receiver).name;
          if (raw_base == "Array") base_name = "Gee.ArrayList";
          else if (raw_base == "Hash") base_name = "Gee.HashMap";
        }
        if (base_name != null) {
          var gargs = new Gee.ArrayList<string> ();
          var targs = new Gee.ArrayList<RbType> ();
          for (int i = 0; i < call.args.size; i++) {
            var arg_expr = call.args.get(i);
            RbType? arg_t = resolve_cast_target_type(arg_expr, symtab, current_ns);
            if (arg_t == null && arg_expr is Ir.VarRefExpr) {
              arg_t = Parser.YardMeta.parse_type(((Ir.VarRefExpr) arg_expr).name);
            }
            if (arg_t == null) arg_t = RbType.dyn();
            targs.add(arg_t);
            gargs.add(arg_t.to_generic_arg());
          }
          var full_t = new RbType(TypeKind.CLASS, @"$base_name<$(string.joinv (", ", gargs.to_array ()))>");
          full_t.type_args.add_all(targs);
          return full_t;
        }
      }
      return null;
    }

    if (!(recv is Ir.VarRefExpr)) return null;
    var name = ((Ir.VarRefExpr) recv).name;


    if (name == null || name.length == 0) return null;

    // 1. Ruby & Vala 64-bit / standard primitive type names
    switch (name) {
    case "Int":
    case "Integer":
    case "Int64":   return RbType.int64();

    case "Float":
    case "Double":  return new RbType(TypeKind.FLOAT);

    case "Bool":
    case "Boolean": return RbType.bool();

    case "String":  return RbType.string();

    case "Dynamic":
    case "Object":  return RbType.dyn();

    // 2. Sized C / Vala scalar types (emits `((int) x)`, `((int32) x)`, `((uint8) x)`, etc.)
    case "CInt":    return new RbType(TypeKind.CLASS, "int");

    case "CUInt":   return new RbType(TypeKind.CLASS, "uint");

    case "Int8":    return new RbType(TypeKind.CLASS, "int8");

    case "Int16":   return new RbType(TypeKind.CLASS, "int16");

    case "Int32":   return new RbType(TypeKind.CLASS, "int32");

    case "UInt8":   return new RbType(TypeKind.CLASS, "uint8");

    case "UInt16":  return new RbType(TypeKind.CLASS, "uint16");

    case "UInt32":  return new RbType(TypeKind.CLASS, "uint32");

    case "UInt64":  return new RbType(TypeKind.CLASS, "uint64");

    case "Long":    return new RbType(TypeKind.CLASS, "long");

    case "ULong":   return new RbType(TypeKind.CLASS, "ulong");

    case "SizeT":   return new RbType(TypeKind.CLASS, "size_t");

    case "SSizeT":  return new RbType(TypeKind.CLASS, "ssize_t");

    case "Char":    return new RbType(TypeKind.CLASS, "char");

    case "UChar":   return new RbType(TypeKind.CLASS, "uchar");
    }

    // 3. Any registered VAPI or Ruby class / interface (direct or namespace-qualified)
    if (symtab.classes.has_key(name)) {
      return new RbType(TypeKind.CLASS, symtab.classes[name].decl.name);
    }

    if (current_ns != null && current_ns.length > 0) {
      var ns = current_ns;
      var q1 = @"$ns.$name";
      if (symtab.classes.has_key(q1)) {
        return new RbType(TypeKind.CLASS, symtab.classes[q1].decl.name);
      }

      int dot = ns.last_index_of(".");
      while (dot > 0) {
        ns = ns.substring(0, dot);
        var q2 = @"$ns.$name";
        if (symtab.classes.has_key(q2)) {
          return new RbType(TypeKind.CLASS, symtab.classes[q2].decl.name);
        }
        dot = ns.last_index_of(".");
      }
    }
    return null;
  }

  namespace Sema {
    public class CastCallInferer : CallInferer {
      construct {
        description = "Infers `Type >> expr` hard casts, `Type.as?(expr)` safe casts, and `Type.is?(expr)` type checks";

        infer.connect((ref ctx) => {
          if (ctx.is_stopped || ctx.call.args.size != 1) return;
          var m = ctx.call.method_name;
          if (m != ">>" && m != "as?" && m != "is?") return;

          var cur_ns = ctx.analyzer.current_class != null ? ctx.analyzer.current_class.decl.namespace_name : null;
          var target_t = resolve_cast_target_type(ctx.call.receiver, ctx.analyzer.symtab, cur_ns);

          if (target_t == null) return;

          // 1. `Type >> expr` -> hard cast `(Type) expr`
          if (m == ">>") {
            ctx.stop(target_t);
            return;
          }

          // 2. `Type.as?(expr)` -> safe Vala `expr as Type` (nullable `Type?`)
          if (m == "as?" && target_t.kind == TypeKind.CLASS) {
            ctx.stop(target_t.as_nullable());
            return;
          }

          // 3. `Type.is?(expr)` -> Vala `expr is Type` (`bool`)
          if (m == "is?" && target_t.kind == TypeKind.CLASS) {
            ctx.stop(RbType.bool());
            return;
          }
        });
      }
    }
  }


  namespace Codegen {
    public class CastCallEmitter : ValaEmitter.CallEmitter {
      construct {
        description = "Emits `Type >> expr` -> `((Type) expr)`, `Type.as?(expr)` -> `(expr as Type)`, `Type.is?(expr)` -> `(expr is Type)`";

        receiver.connect((ref ctx) => {
          if (ctx.is_stopped || ctx.call.args.size != 1) return ctx.emitted;
          var m = ctx.call.method_name;
          if (m != ">>" && m != "as?" && m != "is?") return ctx.emitted;

          var cur_ns = ctx.iface != null ? ctx.iface.namespace_name : null;
          var target_t = resolve_cast_target_type(ctx.call.receiver, ctx.emitter.symtab, cur_ns);
          if (target_t == null) return ctx.emitted;

          var arg = ctx.call.args.get(0);
          var val_code = ctx.emitter.emit_expr(arg);

          if (m == ">>") {
            var vtype = target_t.to_vala_type();
            return ctx.stop(@"(($vtype) $val_code)");
          }

          if (m == "as?" && target_t.kind == TypeKind.CLASS) {
            return ctx.stop(@"($val_code as $(target_t.class_name))");
          }

          if (m == "is?" && target_t.kind == TypeKind.CLASS) {
            return ctx.stop(@"($val_code is $(target_t.class_name))");
          }

          return ctx.emitted;
        });

      }
    }
  }

  public class CastLanguageFeature : LanguageFeature {
    construct {
      description = "First-class type casts (`Type >> val`, `Type.as?(val)`, `Type.is?(val)`)";
      call_inferer = new Sema.CastCallInferer();
      call_emitter = new Codegen.CastCallEmitter();
    }
  }
}
