# @namespace Ruby2Vala.Sema
package "src/ast/RbType.vala"
package "src/ast/IrNodes.vala"
package "src/sema/SymbolTable.vala"
package "src/sema/TypeAnalyzer.vala"
package "src/parser/YardParser.vala"
package "src/sema/call_inferer.vala"

class ClassAsReceiverCallInferer < CallInferer
  # @param expr [Ruby2Vala::Ir::Expr?]
  # @return [String?]
  def extract_const_path(expr)
    return nil if expr == nil

    if expr.is_a?(Ruby2Vala::Ir::VarRefExpr)
      # @type [Ruby2Vala.Ir.VarRefExpr]
      vref = expr
      if vref.name.length > 0
        ch = vref.name.get(0)
        if ch >= 65 && ch <= 90
          return vref.name
        end
      end
      return nil
    end

    return nil
  end




  def initialize
    self.description = "CallInferer for when Class is as recvr"

    method(:infer).connect { |_, ctx|
      return if ctx.is_stopped

      call = ctx.call

      # 6. Class-level `[]`:
      #    a) User-defined static `[]` (`class << Bar; def [](*o); ...; end; end` or `def self.[](*o)`)
      #    b) Empty typed/untyped collection literal: `Array[]`, `Hash[]`, `SomeType[]`
      #    c) Generic type application: `Gee::HashSet[String]`, `Array[String]`, `Hash[String, Integer]`
      vref_recv = Ir::VarRefExpr.as?(call.receiver)
      if vref_recv != nil && call.method_name == "[]"
        # Built-in collection initializers & type applications: `Array[]`, `Hash[]`, `Array[T]`, `Hash[K, V]`, `Hash[pairs]`
        if vref_recv.name == "Array" || vref_recv.name == "Hash"
          if call.args.size == 0
            call.inferred_type = (vref_recv.name == "Array") ? RbType.array_of(RbType.dyn()) : RbType.hash_of(RbType.string(), RbType.dyn())
            ctx.stop(call.inferred_type)
            return
          end

          # `Hash[[[k, v], ...]]` / `Hash[URI.decode_www_form(q)]`:
          # NOTE (self-hosting): `TypeAnalyzer#infer_call` already inferred `call.args` before invoking
          # `CallInferer`s, so read `call.args[0].inferred_type` directly instead of calling
          # `ctx.analyzer.infer_expr(..., ctx.scope)` (`CallInferContext#scope` is `internal` and
          # unavailable to external `.vala` package introspection).
          if vref_recv.name == "Hash" && call.args.size == 1
            arg0_t = call.args[0].inferred_type
            if arg0_t.kind == TypeKind::ARRAY || arg0_t.kind == TypeKind::VALA_ARRAY
              inner_t = arg0_t.type_args.size > 0 ? arg0_t.type_args[0] : RbType.dyn
              pair_elem_t = ((inner_t.kind == TypeKind::ARRAY || inner_t.kind == TypeKind::VALA_ARRAY) && inner_t.type_args.size > 0) ? inner_t.type_args[0].copy : RbType.dyn
              call.inferred_type = RbType.hash_of(pair_elem_t, pair_elem_t)
              ctx.stop(call.inferred_type)
              return
            end
          end

          # @type [Array<String>]
          raw_args = []
          a_idx = 0
          while a_idx < call.args.length
            a = call.args[a_idx]
            a_vref = Ir::VarRefExpr.as?(a)
            raw_args << (a_vref != nil ? a_vref.name : a.inferred_type.to_vala_type)
            a_idx += 1
          end
          if vref_recv.name == "Array"
            elem_t = Ruby2Vala::Parser::YardMeta.parse_type(raw_args[0])
            ctx.stop(RbType.array_of(elem_t))
            return
          else
            k_t = raw_args.length > 0 ? Ruby2Vala::Parser::YardMeta.parse_type(raw_args[0]) : RbType.string
            v_t = raw_args.length > 1 ? Ruby2Vala::Parser::YardMeta.parse_type(raw_args[1]) : RbType.dyn
            ctx.stop(RbType.hash_of(k_t, v_t))
            return
          end
        end

        csym = ctx.analyzer.resolve_class_symbol(vref_recv.name)
        if csym != nil
          # Detect generic type application (`Set[T]`, `Set[String]`) even when a generic class
          # defines `def self.[]`.
          # NOTE (self-hosting): reuse `extract_const_path(arg)` (which already handles `VarRefExpr`
          # uppercase type names safely under `--lean`) instead of `String#get(0)` on `VarRefExpr#name`.
          is_generic_type_app = false
          if call.args.size > 0 && csym.decl.generic_params.size == call.args.size
            all_type_refs = true
            ti = 0
            while ti < call.args.length
              if extract_const_path(call.args[ti]) == nil
                all_type_refs = false
                break
              end
              ti += 1
            end
            is_generic_type_app = all_type_refs
          end

          # a) Static `[]` (`get` / `_op_get` / `[]`) defined on the class
          if !is_generic_type_app
            # @type [String?]
            op_get_name = if csym.static_methods.has_key("get")
                            "get"
                          elsif csym.static_methods.has_key("_op_get")
                            "_op_get"
                          elsif csym.static_methods.has_key("[]")
                            "[]"
                          else
                            nil
                          end
            if op_get_name != nil
              # @type [RbType?]
              rt = nil
              if ctx.analyzer.do_resolved(rt, csym, call, nil, true, op_get_name, nil, true)
                ctx.stop(rt) if rt != nil
                return
              end
            end

            # b) Empty typed array initializer: `SomeType[]`
            if call.args.size == 0
              elem_t = RbType.new(TypeKind::CLASS, csym.decl.name)
              call.inferred_type = RbType.array_of(elem_t)
              ctx.stop(call.inferred_type)
              return
            end
          end

          # c) Generic type application: `Gee::HashSet[String]`, `Box[Integer]`, `Set[T]`
          # @type [Array<String>]
          gargs = []
          a_idx = 0
          while a_idx < call.args.length
            a = call.args[a_idx]
            a_vref = Ir::VarRefExpr.as?(a)
            raw_t = a_vref != nil ? a_vref.name : a.inferred_type.to_vala_type
            gargs << Ruby2Vala::Parser::YardMeta.parse_type(raw_t).to_generic_arg
            a_idx += 1
          end

          gen_type = RbType.new(TypeKind::CLASS, "#{csym.decl.name}<#{gargs.join(", ")}>")
          ctx.stop(gen_type)
          return
        end
      end



      # 7b. Constructor on generic type application: `Gee::HashSet[String].new(...)`, `Array[String].new`, `Hash[String, Integer].new`
      recv_call = Ir::CallExpr.as?(call.receiver)
      if recv_call != nil && recv_call.method_name == "[]" &&
         (call.method_name == "new" || call.method_name.start_with?("new_"))
        recv_t = call.receiver.inferred_type
        if recv_t.kind == TypeKind::ARRAY || recv_t.kind == TypeKind::HASH
          call.inferred_type = recv_t.copy
          ctx.stop(call.inferred_type)
          return
        end
        if recv_t.kind == TypeKind::CLASS && recv_t.class_name != nil && recv_t.class_name.include?("<")
          lt = recv_t.class_name.index("<")
          base_cls = recv_t.class_name[0, lt]
          csym = ctx.analyzer.resolve_class_symbol(base_cls)
          is_named_new = call.method_name.start_with?("new_")
          name = if call.method_name == "new" && csym != nil && csym.methods.has_key("initialize")
                   "initialize"
                 elsif call.method_name == "new" && csym != nil && csym.methods.has_key(".new")
                   ".new"
                 elsif is_named_new
                   call.method_name[4, call.method_name.length - 4]
                 else
                   "new"
                 end

          if csym != nil
            # @type [RbType?]
            rt = nil
            ctx.analyzer.do_resolved(rt, csym, call, nil, is_named_new, name, recv_t.copy, true)
          end
          call.inferred_type = recv_t.copy
          ctx.stop(call.inferred_type)
          return
        end
      end

      



      # 7. Standard constructor call: `ClassName.new(...)`, `Ns::ClassName.new(...)`, or `ClassName.new_foo(...)`
      
      recv_cls_name = extract_const_path(call.receiver)
     
      if recv_cls_name != nil && (call.method_name == "new" || call.method_name.start_with?("new_"))
        cls_name = recv_cls_name
        csym = ctx.analyzer.resolve_class_symbol(cls_name)
        if csym != nil
          #<<~VALA
          #  stderr.printf(@"LOOKING_FOR_STRUCT: $(csym.decl.name) - is_struct: $(csym.is_struct)\n");
          #VALA
          if csym.is_struct && call.method_name == "new"
            sqname = (csym.decl.namespace_name != nil && csym.decl.namespace_name.length > 0 && !csym.decl.name.include?(".")) ? "#{csym.decl.namespace_name}.#{csym.decl.name}" : csym.decl.name
            sqtype = RbType.new(TypeKind::CLASS, sqname)
            if csym.methods.has_key("initialize")
              # @type [Ruby2Vala::RbType?]
              rt = nil
              ctx.analyzer.do_resolved(rt, csym, call, nil, false, "initialize", sqtype, false)
            end
            call.inferred_type = sqtype
            ctx.stop(call.inferred_type)
            return
          end



          name = call.method_name
          mr = false

          if call.method_name == "new"
            if csym.methods.has_key("initialize")
              name = "initialize"
            elsif csym.methods.has_key(".new")
              name = ".new"
            end
          elsif call.method_name.start_with?("new_")
            if csym.methods.has_key(call.method_name)
              name = call.method_name
            else
              name = call.method_name[4, call.method_name.length - 4]
            end
            mr = true
          end


                    # @type [RbType?]
          rt = nil
          if ctx.analyzer.do_resolved(rt, csym, call, nil, true, name, RbType.new(TypeKind::CLASS, csym.decl.name), mr)
            ctx.stop(rt || RbType.new(TypeKind::CLASS, csym.decl.name))
            return
          end
        end
      end

      # 8. Static class property & method call: `ClassName.prop` or `ClassName.some_method(...)`
      if vref_recv != nil
        cls_name = vref_recv.name
        csym = ctx.analyzer.resolve_class_symbol(cls_name)
        if csym != nil
          is_prop_write = call.method_name.end_with?("=") &&
                          call.method_name != "==" && call.method_name != "!=" &&
                          call.method_name != "<=" && call.method_name != ">=" &&
                          call.method_name != "[]=" && call.args.size == 1
          prop_lookup = is_prop_write ? call.method_name.replace("=", "") : call.method_name

          prop = ctx.analyzer.resolve_property(cls_name, prop_lookup)
          if prop != nil && (is_prop_write || call.args.size == 0)
            call.is_property_access = true
            if is_prop_write
              # @type [Ruby2Vala.Ir.Expr]
              rhs = call.args.get(0)
              if ctx.analyzer.needs_cast(rhs.inferred_type, prop.rb_type)
                rhs.cast_to = prop.rb_type
              end
            end
            call.inferred_type = prop.rb_type.copy()
            ctx.stop(call.inferred_type)
            return
          end

          # @type [RbType?]
          rt = nil
          if ctx.analyzer.do_resolved(rt, csym, call, nil, true, nil, nil, true)
            ctx.stop(rt) if rt != nil
            return
          end
        else
          ns_m = ctx.analyzer.resolve_method(nil, "#{cls_name}.#{call.sane_method_name}")
          #puts "HERE: #{cls_name}.#{call.sane_method_name}"
          if ns_m != nil
            # @type [RbType?]
            rt = nil
            if ctx.analyzer.do_resolved(rt, nil, call, ns_m, true, nil, nil, true)
              ctx.stop(rt) if rt != nil
              return
            end
          end
        end
      end

    }
  end
end
