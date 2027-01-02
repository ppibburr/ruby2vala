namespace Ruby2Vala {
    internal static bool is_enumerable_object (RbType? t) {
      if (t == null || t.kind != TypeKind.CLASS || t.class_name == null) return false;
      return t.class_name.has_prefix("RubyRuntime.Generator<") ||
             t.class_name.has_prefix("RubyRuntime.Enumerator<") ||
             t.class_name.has_prefix("RubyRuntime.Enumerable<") ||
             t.class_name.has_prefix("RubyRuntime.ObjectEnumerable<") ||
             t.class_name.has_prefix("RubyRuntime.EnumerableImplementor<") ||
             t.class_name.has_prefix("RubyRuntime.ObjectInstanceEnumerable<");
    }  
}

namespace Ruby2Vala.Codegen {
  public class CollectionCallEmitter : ValaEmitter.CallEmitter {
    private int _find_id = 0;

    construct {
      description = "Core CollectionCallEmitter\n   -- handles Array/Gee.ArrayList/GLib.List operations";

      receiver.connect((ref ctx) => {
        if (ctx.is_stopped) return ctx.emitted;

        var call    = ctx.call;
        var rkind   = ctx.rkind;
        var emitter = ctx.emitter;
        var rcode   = ctx.rcode;

        if (is_enumerable_object(ctx.call.receiver.inferred_type)) return ctx.emitted;

        bool is_gee_list = (rkind == TypeKind.CLASS && ctx.call.receiver.inferred_type.class_name != null &&
                            ctx.call.receiver.inferred_type.class_name.has_prefix("Gee.ArrayList") &&
                            call.method_name != "add");

        bool is_dyn_collection = (rkind == TypeKind.DYNAMIC && call.resolved_method == null);

        if (rkind == TypeKind.UNKNOWN && rcode != "ENV" && call.resolved_method == null &&
            !(call.receiver is Ir.VarRefExpr && (emitter.symtab.classes.has_key(rcode) || rcode == "Array" || rcode == "Hash"))) {

          if (call.method_name == "<<" && call.args.size == 1) {
            var val = emitter.emit_expr(call.args.get(0));
            return ctx.stop(@"$rcode.add ($val)");
          }

          // Index read: arr[i]
          if (call.method_name == "[]" && call.args.size == 1) {
            var arg0 = call.args.get(0);
            var idx = emitter.emit_expr(arg0);
            bool pos_lit = (arg0 is Ir.LiteralExpr && arg0.inferred_type.kind == TypeKind.INT && !idx.has_prefix("-"));
            if (rkind == TypeKind.VALA_ARRAY) {
              return ctx.stop(pos_lit ? @"$rcode[(int) ($idx)]" : @"$rcode[((int) ($idx) < 0 ? $rcode.length + (int) ($idx) : (int) ($idx))]");
            }

            return ctx.stop(pos_lit ? @"$rcode.get ((int) ($idx))" : @"RubyRuntime.list_at ($rcode, $idx)");
          }
        }

        bool is_list_class = (rkind == TypeKind.CLASS && ctx.receiver.inferred_type.class_name != null &&
                              (ctx.receiver.inferred_type.class_name.has_prefix("GLib.List") ||
                               ctx.receiver.inferred_type.class_name.has_prefix("GLib.SList") ||
                               ctx.receiver.inferred_type.class_name.has_prefix("Gee.ArrayList")));

        // #each. iterate over receiver
        if (call.method_name == "each" && call.iterator_block != null &&
            (rkind == TypeKind.ARRAY || rkind == TypeKind.VALA_ARRAY || is_list_class || is_dyn_collection)) {
          var item_var = call.block_params.size > 0
                         ? escape_vala_ident(call.block_params.get(0))
                         : "_item";

          emitter.emit_pre_stmt(@"foreach (var $item_var in $rcode) {");
          foreach (var s in call.iterator_block.statements) {
            emitter.emit_stmt_into_pre_stmts(s, 1);
          }
          emitter.emit_pre_stmt("}");

          return ctx.stop("");
        }

        // #each. return Enumerator on bare each
        if (call.method_name == "each" && call.iterator_block == null && call.args.size == 0 &&
            (rkind == TypeKind.ARRAY || is_gee_list)) {
          var vtype = call.inferred_type.to_vala_type();
          return ctx.stop(@"new $vtype.from_gee ($rcode.iterator ())");
        }

        if (is_dyn_collection) {
          if (call.method_name == "to_a" && call.args.size == 0) {
            return ctx.stop(rcode);
          }
          if ((call.method_name == "length" || call.method_name == "size") && call.args.size == 0) {
            return ctx.stop(@"((int64) $rcode.size)");
          }
          if ((call.method_name == "include?" || call.method_name == "member?" || call.method_name == "contains") && call.args.size == 1) {
            var val = emitter.emit_expr(call.args.get(0));
            return ctx.stop(@"RubyRuntime.list_contains ($rcode, $val)");
          }
        }

        if (rkind == TypeKind.ARRAY || rkind == TypeKind.VALA_ARRAY || is_gee_list) {
          if (call.method_name == "to_a" && call.args.size == 0 && is_gee_list) {
            return ctx.stop(rcode);
          }

          if (call.method_name == "to_array" && call.args.size == 0 && (rkind == TypeKind.ARRAY || is_gee_list)) {
            var recv_type = call.receiver.inferred_type;
            var ekind = recv_type.element_type != null ? recv_type.element_type.kind : TypeKind.UNKNOWN;

            if (ekind == TypeKind.STRING) {
              return ctx.stop(@"RubyRuntime.to_strv ($rcode)");
            }
          }
          
          if (call.method_name == "to_h" && call.args.size == 0) {
            var htype = call.inferred_type.to_vala_type();
            var h_v = @"_toh_$(emitter.temp_counter++)";
            emitter.emit_pre_stmt(@"var $h_v = new $htype ();");
            emitter.emit_pre_stmt(@"foreach (var _pair in $rcode) { if (_pair.size >= 2) $h_v.set (_pair.get (0), _pair.get (1)); }");
            return ctx.stop(h_v);
          }


          if (call.method_name == "index" && call.args.size == 1 && call.iterator_block == null) {
            var item_code = emitter.emit_expr(call.args.get(0));
            if (rkind == TypeKind.VALA_ARRAY) {
              return ctx.stop(@"RubyRuntime.array_index ($rcode, $item_code)");
            }
            return ctx.stop(@"RubyRuntime.list_index ($rcode, $item_code)");
          }

          // Append: arr << val
          if ((call.method_name == "<<" || call.method_name == "push" || call.method_name == "add") && call.args.size == 1) {
            var val = emitter.emit_expr(call.args.get(0));

            if (rkind == TypeKind.VALA_ARRAY) {
              emitter.emit_pre_stmt(@"$rcode += $val;");
            }
            else {
              emitter.emit_pre_stmt(@"$rcode.add ($val);");
            }
            return ctx.stop(rcode);
          }
          
          

          // Index read or Range slice: arr[i] / arr[a..b]
          if (call.method_name == "[]" && call.args.size == 1) {
            var arg0 = call.args.get(0);
            if (arg0 is Ir.RangeExpr) {
              var rng = (Ir.RangeExpr) arg0;
              var start_c = emitter.emit_expr(rng.start_expr);
              var end_c = emitter.emit_expr(rng.end_expr);
              return ctx.stop(rng.is_exclusive
                ? @"RubyRuntime.list_slice_excl ($rcode, $start_c, $end_c)"
                : @"RubyRuntime.list_slice_incl ($rcode, $start_c, $end_c)");
            }
            var idx = emitter.emit_expr(arg0);
            bool pos_lit = (arg0 is Ir.LiteralExpr && arg0.inferred_type.kind == TypeKind.INT && !idx.has_prefix("-"));
            if (rkind == TypeKind.VALA_ARRAY) {
              return ctx.stop(pos_lit ? @"$rcode[(int) ($idx)]" : @"$rcode[((int) ($idx) < 0 ? $rcode.length + (int) ($idx) : (int) ($idx))]");
            }

            return ctx.stop(pos_lit ? @"$rcode.get ((int) ($idx))" : @"RubyRuntime.list_at ($rcode, $idx)");
          }


          // Index write: arr[i] = val
          if (call.method_name == "[]=" && call.args.size == 2) {
            var arg0 = call.args.get(0);
            var idx = emitter.emit_expr(arg0);
            var val = emitter.emit_expr(call.args.get(1));
            bool pos_lit = (arg0 is Ir.LiteralExpr && arg0.inferred_type.kind == TypeKind.INT && !idx.has_prefix("-"));

            if (rkind == TypeKind.VALA_ARRAY) {
              var i_expr = pos_lit ? @"(int) ($idx)" : @"((int) ($idx) < 0 ? $rcode.length + (int) ($idx) : (int) ($idx))";
              emitter.emit_pre_stmt(@"$rcode[$i_expr] = $val;");
              return ctx.stop(val);
            }

            if (pos_lit) {
              emitter.emit_pre_stmt(@"$rcode.set ((int) ($idx), $val);");
            } else {
              emitter.emit_pre_stmt(@"RubyRuntime.list_set ($rcode, $idx, $val);");
            }
            return ctx.stop(val);
          }

          // Length / Size
          if ((call.method_name == "length" || call.method_name == "size") && call.args.size == 0) {
            return ctx.stop(rkind == TypeKind.VALA_ARRAY ? @"((int64) $rcode.length)" : @"((int64) $rcode.size)");
          }

          if ((call.method_name == "include?" || call.method_name == "member?" || call.method_name == "contains") && call.args.size == 1) {
            var val = emitter.emit_expr(call.args.get(0));
            if (rkind == TypeKind.VALA_ARRAY) {
              return ctx.stop(@"($val in $rcode)");
            }
            return ctx.stop(@"RubyRuntime.list_contains ($rcode, $val)");
          }

          // Join elements into a single string: arr.join(sep = "")
          if (call.method_name == "join" && call.args.size <= 1) {
            string sep = call.args.size == 1
                         ? emitter.emit_as_string(call.args.get(0))
                         : "\"\"";

            var recv_t = ctx.receiver != null ? ctx.receiver.inferred_type : null;
            var elem_t = (recv_t != null && recv_t.type_args.size > 0)
                         ? recv_t.type_args.get(0)
                         : RbType.dyn();

            // Fast path: already string elements
            if (elem_t.kind == TypeKind.STRING) {
              if (rkind == TypeKind.VALA_ARRAY) {
                return ctx.stop(@"string.joinv ($sep, $rcode)");
              }
              var sb_v = @"_jsb_$(emitter.temp_counter++)";
              var idx_v = @"_ji_$(emitter.temp_counter++)";
              emitter.emit_pre_stmt(@"var $sb_v = new GLib.StringBuilder ();");
              emitter.emit_pre_stmt(@"for (int $idx_v = 0; $idx_v < $rcode.size; $idx_v++) { if ($idx_v > 0) $sb_v.append ($sep); $sb_v.append ($rcode.get ($idx_v)); }");
              return ctx.stop(@"$sb_v.str");
            }

            // Coercion path: stringify int64 / float / bool / RbValue / Object elements
            int id = emitter.temp_counter++;
            string tmp_arr = @"_join_arr_$id";
            string item_var = @"_join_el_$id";

            emitter.emit_pre_stmt(@"string[] $tmp_arr = {};");
            emitter.emit_pre_stmt(@"foreach (var $item_var in $rcode) {");
            emitter.indent_level++;

            if (elem_t.kind == TypeKind.INT || elem_t.kind == TypeKind.FLOAT || elem_t.kind == TypeKind.BOOL) {
              emitter.emit_pre_stmt(@"$tmp_arr += $item_var.to_string ();");
            }
            else if (elem_t.kind == TypeKind.DYNAMIC || elem_t.kind == TypeKind.UNKNOWN) {
              emitter.emit_pre_stmt(@"$tmp_arr += ($item_var != null ? $item_var.to_s () : \"\");");
            }
            else {
              emitter.emit_pre_stmt(@"$tmp_arr += ($item_var != null ? $item_var.to_string () : \"\");");
            }

            emitter.indent_level--;
            emitter.emit_pre_stmt("}");

            return ctx.stop(@"string.joinv ($sep, $tmp_arr)");
          }

          // .map { |x| ... }
          if ((call.method_name == "map" || call.method_name == "collect") && call.iterator_block != null) {
            return ctx.stop(emitter.emit_map_loop(call, rcode));
          }

          // .select { |x| ... }
          if ((call.method_name == "find_all" || call.method_name == "select" || call.method_name == "filter") && call.iterator_block != null) {
            return ctx.stop(emitter.emit_select_loop(call, rcode));
          }

          // `arr.find { |q| cond }` / `arr.detect { |q| cond }`
          if ((ctx.call.method_name == "find" || ctx.call.method_name == "detect") &&
              ctx.call.iterator_block != null) {
            int id = _find_id++;
            string res_var = @"_found_$id";
            string item_var = ctx.call.block_params.size > 0
                              ? ctx.call.block_params.get(0)
                              : @"_item_$id";

            // Determine nullable element type for `_found_N` (e.g. `int64?`, `string?`, `MyClass?`)
            string elem_vala = "RubyRuntime.RbValue?";
            bool is_unboxed_int = false;

            if (ctx.receiver != null && ctx.receiver.inferred_type.type_args.size > 0) {
              var et = ctx.receiver.inferred_type.type_args.get(0).as_nullable();
              elem_vala = et.to_vala_type();
              is_unboxed_int = (et.kind == TypeKind.INT);
            }

            ctx.emitter.emit_pre_stmt(@"$elem_vala $res_var = null;");
            string iter_type = is_unboxed_int ? "int64" : "var";
            ctx.emitter.emit_pre_stmt(@"foreach ($iter_type $item_var in $(ctx.rcode)) {");
            ctx.emitter.indent_level++;

            var stmts = ctx.call.iterator_block.statements;

            // Emit any setup statements before the final predicate expression
            for (int i = 0; i < stmts.size - 1; i++) {
              ctx.emitter.emit_stmt(stmts.get(i));
            }

            // Evaluate the final predicate expression in the block
            if (stmts.size > 0 && stmts.get(stmts.size - 1) is Ir.ExprStmt) {
              var pred_expr = ((Ir.ExprStmt) stmts.get(stmts.size - 1)).expr;
              var pred_code = ctx.emitter.emit_expr(pred_expr);
              ctx.emitter.flush_pre_stmts();
              string cond = (pred_expr.inferred_type.kind == TypeKind.BOOL)
                            ? pred_code
                            : @"RbValue.is_truthy ($pred_code)";
              ctx.emitter.emit_pre_stmt(@"if ($cond) {");
              ctx.emitter.indent_level++;
              ctx.emitter.emit_pre_stmt(@"$res_var = $item_var;");
              ctx.emitter.emit_pre_stmt("break;");
              ctx.emitter.indent_level--;
              ctx.emitter.emit_pre_stmt("}");
            }

            ctx.emitter.indent_level--;
            ctx.emitter.emit_pre_stmt("}");

            return ctx.stop(res_var);
          }
        }
      });
    }
  }
}

