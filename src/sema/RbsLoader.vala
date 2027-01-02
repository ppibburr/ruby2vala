namespace Ruby2Vala.Sema {
  public class RbsLoader : Object {
    public static RbType parse_rbs_type (string raw) {
      var t = raw.strip();
      if (t == "untyped") return RbType.dyn();
      if (t == "Symbol") return RbType.string();
      if (t == "Regexp") return new RbType(TypeKind.REGEX);
            if (t == "bool" || t == "Boolean") return RbType.bool();

      // Normalize RBS `Array[T]` / `Hash[K, V]` -> `Array<T>` / `Hash<K, V>` for YardMeta.parse_type
      var normalized = t.replace("[", "<").replace("]", ">");
      return Ruby2Vala.Parser.YardMeta.parse_type(normalized);
    }

    public static void load_rbs_file (string path, SymbolTable symtab) {
      if (!FileUtils.test(path, FileTest.IS_REGULAR)) return;
      string content;
      try {
        FileUtils.get_contents(path, out content);
      } catch (Error e) {
        return;
      }

      var ns_stack = new Gee.ArrayList<string> ();
      ClassSymbol? cur_cls = null;
      string? pending_vala_name = null;

      foreach (var raw_line in content.split("\n")) {
        var line = raw_line.strip();
        if (line.length == 0) continue;

        if (line.has_prefix("# @vala_name ")) {
          pending_vala_name = line.substring(13).strip();
          continue;
        }
        if (line.has_prefix("#")) continue;

        if (line.has_prefix("module ")) {
          var mod_name = line.substring(7).strip().replace("::", ".");
          ns_stack.add(mod_name);
          pending_vala_name = null;
          continue;
        }

        if (line.has_prefix("class ")) {
          var rest = line.substring(6).strip();
          int lt = rest.index_of("<");
          var cname = (lt > 0 ? rest.substring(0, lt) : rest).strip();
          var full_name = ns_stack.size > 0
                          ? @"$(string.joinv (".", ns_stack.to_array ())).$cname"
                          : cname;
          if (symtab.classes.has_key(full_name)) {
            cur_cls = symtab.classes[full_name];
          } else if (symtab.classes.has_key(cname)) {
            cur_cls = symtab.classes[cname];
          } else {
            cur_cls = null;
          }
          pending_vala_name = null;
          continue;
        }

        if (line == "end") {
          if (cur_cls != null) {
            cur_cls = null;
          } else if (ns_stack.size > 0) {
            ns_stack.remove_at(ns_stack.size - 1);
          }
          pending_vala_name = null;
          continue;
        }

        if (cur_cls != null && (line.has_prefix("attr_accessor ") || line.has_prefix("attr_reader ") || line.has_prefix("attr_writer "))) {
          int sp = line.index_of(" ");
          var rest = line.substring(sp + 1).strip();
          int colon = rest.index_of(":");
          if (colon > 0) {
            var pname = rest.substring(0, colon).strip();
            var ptype = parse_rbs_type(rest.substring(colon + 1));
            if (cur_cls.properties.has_key(pname)) {
              cur_cls.properties[pname].rb_type = ptype;
            }
          }
          continue;
        }

        if (line.has_prefix("def ")) {
          var cur_ns = ns_stack.size > 0 ? string.joinv(".", ns_stack.to_array()) : null;
          apply_rbs_def(line, cur_cls, cur_ns, pending_vala_name, symtab);
          pending_vala_name = null;
        }

      }
    }

    private static void apply_rbs_def (string line, ClassSymbol? csym, string? cur_ns, string? vala_name_hint, SymbolTable symtab) {

      var body = line.substring(4).strip();
      bool is_static = false;
      if (body.has_prefix("self.")) {
        is_static = true;
        body = body.substring(5);
      }

      int colon = body.index_of(":");
      if (colon <= 0) return;
      var rb_name = body.substring(0, colon).strip();
      var sig = body.substring(colon + 1).strip();

      var lookup_name = vala_name_hint ?? sanitize_rb_ident(rb_name);
      Ir.MethodDecl? m = null;

      if (csym != null) {
        var map = is_static ? csym.static_methods : csym.methods;
        m = map.has_key(lookup_name) ? map[lookup_name] : (map.has_key(rb_name) ? map[rb_name] : null);
        if (m == null && rb_name == "initialize" && map.has_key(".new")) {
          m = map[".new"];
        }
        if (m != null && lookup_name != rb_name && rb_name != "initialize") {
          m.emit_name = lookup_name;
          if (!map.has_key(rb_name)) {
            map[rb_name] = m;
          }
        }
      } else {
        var q_lookup = (cur_ns != null && cur_ns.length > 0 && !lookup_name.contains("."))
                       ? @"$cur_ns.$lookup_name"
                       : lookup_name;
        if (symtab.global_methods.has_key(q_lookup)) {
          m = symtab.global_methods[q_lookup];
        } else if (symtab.global_methods.has_key(lookup_name)) {
          m = symtab.global_methods[lookup_name];
        } else if (symtab.global_methods.has_key(rb_name)) {
          m = symtab.global_methods[rb_name];
        }
      }


      if (m == null) return;

      int lp = sig.index_of("(");
      int rp = find_matching_paren(sig, lp);
      if (lp < 0 || rp < 0) return;

      var params_str = sig.substring(lp + 1, rp - lp - 1).strip();
      var after_params = sig.substring(rp + 1).strip();

      // Parse return type after `->`
      int arrow = after_params.last_index_of("->");
      if (arrow >= 0 && !m.is_constructor) {
        var ret_str = after_params.substring(arrow + 2).strip();
        m.return_type = parse_rbs_type(ret_str);
        m.return_explicit = true;
      }

      // Parse parameters: `[*|**][?]Type [name]` or `[?]name: Type`
      var parts = split_top_level_commas(params_str);
      int p_idx = 0;
      foreach (var raw_p in parts) {
        var pstr = raw_p.strip();
        if (pstr.length == 0 || p_idx >= m.params.size) continue;
        var ir_p = m.params.get(p_idx);

        if (pstr.has_prefix("**")) {
          ir_p.is_keyword_rest = true;
          var rest_t = pstr.substring(2).strip();
          int sp = rest_t.index_of(" ");
          var val_t = parse_rbs_type(sp > 0 ? rest_t.substring(0, sp) : rest_t);
          ir_p.rb_type = RbType.hash_of(RbType.string(), val_t);
          ir_p.is_explicit = true;
        } else if (pstr.has_prefix("*")) {
          ir_p.is_rest = true;
          var rest_t = pstr.substring(1).strip();
          int sp = rest_t.index_of(" ");
          var elem_t = parse_rbs_type(sp > 0 ? rest_t.substring(0, sp) : rest_t);
          ir_p.rb_type = RbType.array_of(elem_t);
          ir_p.is_explicit = true;
        } else if (pstr.contains(":") && !pstr.contains("::")) {
          ir_p.is_keyword = true;
          int c_idx = pstr.index_of(":");
          var kw_t = parse_rbs_type(pstr.substring(c_idx + 1));
          ir_p.rb_type = kw_t;
          ir_p.is_explicit = true;
        } else {
          var clean_p = pstr.has_prefix("?") ? pstr.substring(1).strip() : pstr;
          int sp = clean_p.last_index_of(" ");
          var t_str = (sp > 0) ? clean_p.substring(0, sp).strip() : clean_p;
          ir_p.rb_type = parse_rbs_type(t_str);
          ir_p.is_explicit = true;
        }
        p_idx++;
      }

      // Check for trailing block `?{ (DelegateName) -> ... }`
      int blk_start = after_params.index_of("{");
      if (blk_start >= 0 && p_idx < m.params.size) {
        int blp = after_params.index_of("(", blk_start);
        int brp = after_params.index_of(")", blp > 0 ? blp : blk_start);
        if (blp >= 0 && brp > blp) {
          var del_name = after_params.substring(blp + 1, brp - blp - 1).strip().replace("::", ".");
          bool del_nullable = false;
          if (del_name.has_suffix("?")) {
            del_nullable = true;
            del_name = del_name.substring(0, del_name.length - 1).strip();
          }
          var ns_prefix = (csym != null && csym.decl.namespace_name != null && csym.decl.namespace_name.length > 0)
                          ? csym.decl.namespace_name
                          : cur_ns;
          if (!del_name.contains(".") && ns_prefix != null && ns_prefix.length > 0) {
            var qdel = @"$ns_prefix.$del_name";
            if (symtab.delegates.has_key(qdel)) {
              del_name = qdel;
            }
          }


          var blk_p = m.params.get(p_idx);
          if (blk_p.rb_type == null) blk_p.rb_type = RbType.unknown();
          blk_p.rb_type.kind = TypeKind.DELEGATE;
          blk_p.rb_type.class_name = del_name;
          blk_p.rb_type.is_nullable = del_nullable;
          blk_p.is_explicit = true;
          m.block_param_name = blk_p.name;
        }
      }
    }

    private static int find_matching_paren (string s, int open_idx) {
      if (open_idx < 0 || open_idx >= s.length) return -1;
      int depth = 0;
      for (int i = open_idx; i < s.length; i++) {
        if (s[i] == '(') depth++;
        else if (s[i] == ')') {
          depth--;
          if (depth == 0) return i;
        }
      }
      return -1;
    }

    private static Gee.ArrayList<string> split_top_level_commas (string s) {
      var res = new Gee.ArrayList<string> ();
      int depth = 0;
      int start = 0;
      for (int i = 0; i < s.length; i++) {
        char c = s[i];
        if (c == '[' || c == '(' || c == '{') depth++;
        else if (c == ']' || c == ')' || c == '}') depth--;
        else if (c == ',' && depth == 0) {
          res.add(s.substring(start, i - start));
          start = i + 1;
        }
      }
      if (start < s.length) res.add(s.substring(start));
      return res;
    }
  }
}
