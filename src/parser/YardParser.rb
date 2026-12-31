package "src/ast/RbType.vala"
package "src/ast/IrNodes.vala"

# @namespace Ruby2Vala.Parser
class YardTagInfo < GLib::Object
  # @type [String]
  attr_accessor :category
  # @type [String]
  attr_accessor :syntax
  # @type [String]
  attr_accessor :summary

  # @param category [String]
  # @param syntax [String]
  # @param summary [String]
  def initialize(category, syntax, summary)
    @category = category
    @syntax = syntax
    @summary = summary
  end
end


# @namespace Ruby2Vala.Parser
class YardMeta < GLib::Object
  # @type [Gee.HashMap<String, Ruby2Vala.RbType>]
  attr_reader :params
  # @type [Gee.HashMap<String, Ruby2Vala.Ir.ParamDirection>]
  attr_reader :param_dirs
  # @type [Array<String>]
  attr_reader :generic_params
  # @type [Array<Ruby2Vala.RbType>]
  attr_reader :yield_params
  # @type [Ruby2Vala.RbType?]
  attr_accessor :yield_return_type
  # @type [Ruby2Vala.RbType?]
  attr_accessor :return_type
  # @type [Ruby2Vala.RbType?]
  attr_accessor :var_type
  # @type [Boolean]
  attr_accessor :is_gobject
  # @type [Boolean]
  attr_accessor :is_abstract
  # @type [String?]
  attr_accessor :method_decl_name
  # @type [Boolean]
  attr_accessor :is_signal
  # @type [Boolean]
  attr_accessor :is_delegate
  # @type [String?]
  attr_accessor :delegate_name
  # @type [Boolean]
  attr_accessor :is_override
  # @type [String?]
  attr_accessor :namespace_name
  attr_accessor :is_enum
  # @type [Boolean]
  attr_accessor :is_property
  # @type [Boolean]
  attr_accessor :is_get
  # @type [Boolean]
  attr_accessor :is_set
  # @type [Boolean]
  attr_accessor :is_async
  # @type [Array<String>] 
  attr_reader :prerequisites
  # @type [Boolean]
  attr_accessor :is_extern
  # @type [String?]
  attr_accessor :class_decl_name
  # @type [String?]
  attr_accessor :iface_decl_name
  # @type [String?]
  attr_accessor :struct_decl_name
  # @type [String?]
  attr_accessor :parent_name
  # @type [Array<String>]
  attr_reader :included_names
  # @type [Gee.HashMap<String, Ruby2Vala.RbType>]
  attr_reader :fields
  # @type [Boolean]
  attr_accessor :is_struct
  # @type [Array<String>]
  attr_accessor :throws_types

  def initialize
     # @type [Gee.HashMap<String, Ruby2Vala.RbType>]
     @params = Gee::HashMap["string", "Ruby2Vala.RbType"].new
     # @type [Gee.HashMap<String, Ruby2Vala.Ir.ParamDirection>]
     @param_dirs = Gee::HashMap["string", "Ruby2Vala.Ir.ParamDirection"].new

    # @type [Array<String>]
    @generic_params = []
    @yield_params   = []
    @prerequisites  = []
    @throws_types   = []
    @is_gobject  = false
    @is_abstract = false
    @is_signal   = false
    @is_delegate = false
    @is_override = false
    @is_property = false
    @is_get    = false
    @is_set    = false
    @is_async  = false
    @is_struct = false
    @is_extern = false
    @is_enum   = false
    
    
    @included_names = []
    # @type [Gee.HashMap<String, Ruby2Vala.RbType>]
    @fields = Gee::HashMap["string", "Ruby2Vala.RbType"].new
  end

  # @return [Array<YardTagInfo>]
  def self.registered_tags
    # @type [Array<YardTagInfo>]
    tags = []

    # Types & Signatures
    tags << YardTagInfo.new("Types & Signatures", "# @param name [Type]", "Declares parameter type (`in` default)")
    tags << YardTagInfo.new("Types & Signatures", "# @param out name [Type]", "Declares Vala `out` parameter direction")
    tags << YardTagInfo.new("Types & Signatures", "# @param ref name [Type]", "Declares Vala `ref` parameter direction")
    tags << YardTagInfo.new("Types & Signatures", "# @return [Type]", "Declares method or delegate return type")
    tags << YardTagInfo.new("Types & Signatures", "# @type [Type]", "Annotates local variable, constant, or attr type")
    tags << YardTagInfo.new("Types & Signatures", "# @field name [Type]", "Declares struct or class field type")
    tags << YardTagInfo.new("Types & Signatures", "# @generic [T, U]", "Declares generic type parameters on class or method")
    tags << YardTagInfo.new("Types & Signatures", "# @yield [A, B] -> Ret", "Declares block parameter types and return type")
    tags << YardTagInfo.new("Types & Signatures", "# @throws [ErrorType]", "Marks a method or abstract interface method as `throws ErrorType` (defaults to `GLib.Error`)")


    # Classes, Modules & Structs
    tags << YardTagInfo.new("Classes & Structs", "# @namespace Foo::Bar", "Wraps declarations in Vala `namespace Foo.Bar`")
    tags << YardTagInfo.new("Classes & Structs", "# @gobject", "Inherits class from `GLib.Object`")
    tags << YardTagInfo.new("Classes & Structs", "# @struct", "Emits `class` (or `Struct.new`) as a Vala value `struct`")
    tags << YardTagInfo.new("Classes & Structs", "# @abstract", "Marks class or method `abstract` in Vala")
    tags << YardTagInfo.new("Classes & Structs", "# @override", "Forces `override` modifier on method")
    tags << YardTagInfo.new("Classes & Structs", "# @pre-req TypeA, TypeB", "Declares interface prerequisites (`: TypeA, TypeB`)")
    tags << YardTagInfo.new("Classes & Structs", "# @include ModA, ModB", "Includes Vala interfaces in comment-only class decls")
    tags << YardTagInfo.new("Classes & Structs", "# @parent BaseClass", "Sets superclass in comment-only class decls")
    tags << YardTagInfo.new("Classes & Structs", "# @enum", "Emits `class` as a Vala `enum` from constant members")


    # Properties & Signals
    tags << YardTagInfo.new("Properties & Signals", "# @property", "Emits method or attr as a GObject property")
    tags << YardTagInfo.new("Properties & Signals", "# @get / # @set", "Emits custom GObject property getter or setter")
    tags << YardTagInfo.new("Properties & Signals", "# @signal", "Emits method declaration as a GObject `signal`")

    # Concurrency & Delegates
    tags << YardTagInfo.new("Concurrency & Delegates", "# @async", "Emits method as Vala `async` (supports `defer` / `await`)")
    tags << YardTagInfo.new("Concurrency & Delegates", "# @delegate [Name]", "Declares a Vala `delegate` type signature")

    # C / Vala FFI & Standalone Declarations
    tags << YardTagInfo.new("FFI & Declarations", "# @extern", "Registers external VAPI/C symbol without emitting body")
    tags << YardTagInfo.new("FFI & Declarations", "# @method name", "Comment-only method or C extern declaration")
    tags << YardTagInfo.new("FFI & Declarations", "# @class Name", "Comment-only external class declaration")
    tags << YardTagInfo.new("FFI & Declarations", "# @iface Name", "Comment-only external interface declaration")
    tags << YardTagInfo.new("FFI & Declarations", "# @struct Name", "Comment-only external struct declaration")

    return tags
  end

  # @return [String]
  def self.format_tags_help
    # @type [Array<String>]
    lines = []
    lines << "Ruby2Vala Supported YARD Tags:"
    lines << ""
    current_cat = ""
    tags = YardMeta.registered_tags
    i = 0
    while i < tags.length
      t = tags[i]
      if t.category != current_cat
        lines << "" if current_cat.length > 0
        lines << "[#{t.category}]"
        current_cat = t.category
      end
      pad = 28 - t.syntax.length
      spaces = pad > 1 ? (" " * pad) : "  "
      lines << "  #{t.syntax}#{spaces}#{t.summary}"
      i += 1
    end
    lines << ""
    lines << "Type Syntax Examples:"
    lines << "  Integer, Float, Boolean, String, Dynamic, void, CInt, SizeT, UInt8"
    lines << "  String? (nullable), Array<String>, Hash<String, Integer>, UInt8[]"
    return lines.join("\n")
  end


  # @param lines [Array<String>]
  # @return [YardMeta]
  def self.parse_comments(lines)
    meta = YardMeta.new

    i = 0
    while i < lines.length
      line = lines[i].strip
      i += 1

      if line.start_with?("#")
        line = line[1, line.length - 1].strip
      end

      if line == "@gobject"
        meta.is_gobject = true
      elsif line.start_with?("@param ")
        rest = line[7, line.length - 7].strip
        dir = Ruby2Vala::Ir::ParamDirection::IN

        if rest.start_with?("out ")
          dir = Ruby2Vala::Ir::ParamDirection::OUT
          rest = rest[4, rest.length - 4].strip
        elsif rest.start_with?("ref ")
          dir = Ruby2Vala::Ir::ParamDirection::REF
          rest = rest[4, rest.length - 4].strip
        end

                if rest.start_with?("[")
          close_idx = rest.index("]")
          if close_idx > 0
            type_str = rest[1, close_idx - 1]
            key = "_#{meta.params.size}"
            meta.params.set(key, YardMeta.parse_type(type_str))
            meta.param_dirs.set(key, dir)
          end
        else
          sp = rest.index(" ")
          if sp > 0
            pname = rest[0, sp].strip
            tstr = YardMeta.extract_bracket_type(rest[sp + 1, rest.length - sp - 1])
            if tstr != nil
              meta.params.set(pname, YardMeta.parse_type(tstr))
              meta.param_dirs.set(pname, dir)
            end
          end
        end
      
      elsif line == "@async" || line.start_with?("@async ")
        meta.is_async = true

      elsif line == "@property" || line.start_with?("@property ")
        meta.is_property = true
      elsif line == "@get" || line.start_with?("@get ")
        meta.is_get = true
      elsif line == "@set" || line.start_with?("@set ")
        meta.is_set = true

      elsif line == "@signal" || line.start_with?("@signal ")
        meta.is_signal = true
      elsif line == "@delegate" || line.start_with?("@delegate ")
        meta.is_delegate = true
        if line.length > 9
          meta.delegate_name = line[9, line.length - 9].strip
        end
      elsif line.start_with?("@namespace ")
        meta.namespace_name = line[11, line.length - 11].strip.gsub("::", ".")
      elsif line.start_with?("@pre-req ") || line.start_with?("@pre-reqs ") ||
            line.start_with?("@prerequisite ") || line.start_with?("@prerequisites ")
        sp = line.index(" ")
        if sp != nil
          rest = line[sp + 1, line.length - sp - 1].strip
          tstr = YardMeta.extract_bracket_type(rest)
          raw_list = tstr != nil ? tstr : rest
          pparts = raw_list.split(",")
          p_idx = 0
          while p_idx < pparts.length
            clean = pparts[p_idx].strip.gsub("::", ".")
            meta.prerequisites << clean if clean.length > 0 && !meta.prerequisites.contains(clean)
            p_idx += 1
          end
        end
      elsif line.start_with?("@return ")
        tstr = YardMeta.extract_bracket_type(line[8, line.length - 8])
        if tstr != nil
          meta.return_type = YardMeta.parse_type(tstr)
        end
     # elsif line.start_with?(": ")
     #   # Supports trailing `#: Array<String>` / `#: Integer?` shorthand
     #   tstr = line[2, line.length - 2].strip
     #   if tstr.length > 0
     #     meta.var_type = YardMeta.parse_type(tstr)
     #   end
      elsif line.start_with?("@yield ")
        rest = line[7, line.length - 7].strip
        tstr = YardMeta.extract_bracket_type(rest)
        if tstr != nil && tstr.length > 0
          yparts = tstr.split(",")
          y_idx = 0
          while y_idx < yparts.length
            clean = yparts[y_idx].strip
            if clean.length > 0
              meta.yield_params << YardMeta.parse_type(clean)
            end
            y_idx += 1
          end
        end
        
        arrow_idx = rest.index("->")
        
        if arrow_idx != nil
          ret_str = rest[arrow_idx + 2, rest.length - arrow_idx - 2].strip
          ret_str = ret_str[1, ret_str.length - 2].strip if ret_str.start_with?("[") && ret_str.end_with?("]")
          meta.yield_return_type = YardMeta.parse_type(ret_str) if ret_str.length > 0
        end


      elsif line.start_with?("@type ")
        tstr = YardMeta.extract_bracket_type(line[6, line.length - 6])
      
        if tstr != nil
          meta.var_type = YardMeta.parse_type(tstr)
        end
      
      elsif line.start_with?("@generic ")
        tstr = YardMeta.extract_bracket_type(line[9, line.length - 9])
      
        if tstr != nil
          gparts = tstr.split(",")
          g_idx = 0
      
          while g_idx < gparts.length
            clean = gparts[g_idx].strip
      
            if clean.length > 0 && !meta.generic_params.contains(clean)
              meta.generic_params << clean
            end
      
            g_idx += 1
          end
        end
      
      elsif line == "@override" || line.start_with?("@override ")
        meta.is_override = true
      
      elsif line.start_with?("@method ")
        mname = line[8, line.length - 8].strip
      
        if mname.start_with?("::")
          mname = mname[2, mname.length - 2]
        end
      
        meta.method_decl_name = mname
      elsif line == "@throws" || line.start_with?("@throws ") || line == "@raise" || line.start_with?("@raise ")
       sp = line.index(" ")
       if sp != nil
         rest = line[sp + 1, line.length - sp - 1].strip
         tstr = YardMeta.extract_bracket_type(rest)
         raw_list = tstr != nil ? tstr : rest
         tparts = raw_list.split(",")
         t_idx = 0
         while t_idx < tparts.length
           clean = tparts[t_idx].strip.gsub("::", ".")
           meta.throws_types << clean if clean.length > 0 && !meta.throws_types.contains(clean)
           t_idx += 1
         end
       else
         meta.throws_types << "GLib.Error" if !meta.throws_types.contains("GLib.Error")
       end

      elsif line == "@abstract" || line.start_with?("@abstract ")
        meta.is_abstract = true
      
      elsif line == "@extern" || line.start_with?("@extern ")
        meta.is_extern = true
      
      elsif line.start_with?("@class ")
        meta.class_decl_name = line[7, line.length - 7].strip
      
      elsif line.start_with?("@iface ") || line.start_with?("@interface ")
        sp = line.index(" ")
        meta.iface_decl_name = line[sp + 1, line.length - sp - 1].strip if sp != nil
      elsif line == "@struct"
        meta.is_struct = true
      elsif line.start_with?("@struct ")
        meta.struct_decl_name = line[8, line.length - 8].strip
      elsif line == "@enum" || line.start_with?("@enum ")
        meta.is_enum = true

      elsif line.start_with?("@parent ")
        meta.parent_name = line[8, line.length - 8].strip.gsub("::", ".")
        
      elsif line.start_with?("@includes ") || line.start_with?("@include ")
        sp = line.index(" ")
      
        if sp != nil
          rest = line[sp + 1, line.length - sp - 1].strip
          iparts = rest.split(",")
          i_idx = 0
      
          while i_idx < iparts.length
            clean = iparts[i_idx].strip.gsub("::", ".")
            meta.included_names << clean if clean.length > 0 && !meta.included_names.contains(clean)
            i_idx += 1
          end
        end
      
      elsif line.start_with?("@field ")
        rest = line[7, line.length - 7].strip
        sp = rest.index(" ")
      
        if sp != nil && sp > 0
          fname = rest[0, sp].strip
          tstr = YardMeta.extract_bracket_type(rest[sp + 1, rest.length - sp - 1])
      
          if tstr != nil
            meta.fields.set(fname, YardMeta.parse_type(tstr))
          end
        end
      end
    end

    return meta
  end

  # @param s [String]
  # @return [String?]
  def self.extract_bracket_type(s)
    start_idx = s.index("[")
    end_idx = s.rindex("]")
    if start_idx != nil && end_idx > start_idx
      return s[start_idx + 1, end_idx - start_idx - 1].strip
    end
    return nil
  end

  # @param raw_type [String]
  # @return [Ruby2Vala.RbType]
  def self.parse_type(raw_type)
    t = raw_type.strip
    nullable = false

    # Handle "[String, nil]" or "[String?]"
    if t.end_with?("?")
      nullable = true
      t = t[0, t.length - 1].strip
    elsif t.include?(",") && !t.include?("<")
      parts = t.split(",")
      p_idx = 0
      while p_idx < parts.length
        p = parts[p_idx].strip
        if p == "nil"
          nullable = true
        else
          t = p
        end
        p_idx += 1
      end
    end

    # Handle Generics: Array<T>, Hash<K, V>, and external/user generic classes
    lt = t.index("<")
    if lt != nil && lt > 0 && t.end_with?(">")
      base_name = t[0, lt].strip
      inner = t[lt + 1, t.length - lt - 2].strip

      if base_name == "Array"
        res = Ruby2Vala::RbType.array_of(YardMeta.parse_type(inner))
        res.is_nullable = nullable
        return res
      elsif base_name == "Hash"
        kv = inner.split(",")
        k_type = kv.length > 0 ? YardMeta.parse_type(kv[0]) : Ruby2Vala::RbType.string
        v_type = kv.length > 1 ? YardMeta.parse_type(kv[1]) : Ruby2Vala::RbType.dyn
        res = Ruby2Vala::RbType.hash_of(k_type, v_type)
        res.is_nullable = nullable
        return res
      else
        cls_name = base_name.gsub("::", ".")
        gparts = inner.split(",")
        # @type [Array<String>]
        mapped = []
        g_idx = 0
        while g_idx < gparts.length
          mapped << YardMeta.parse_type(gparts[g_idx].strip).to_generic_arg
          g_idx += 1
        end
        res = Ruby2Vala::RbType.new(Ruby2Vala::TypeKind::CLASS, "#{cls_name}<#{mapped.join(", ")}>")
        res.is_nullable = nullable
        return res
      end
    end

    if t.end_with?("[]")
      inner = t[0, t.length - 2].strip
      res = Ruby2Vala::RbType.vala_array_of(YardMeta.parse_type(inner))
      res.is_nullable = nullable
      return res
    end

    # Primitives & Classes
    # @type [Ruby2Vala.RbType]
    result = Ruby2Vala::RbType.unknown
    case t
    when "CInt"
      return Ruby2Vala::RbType.new(Ruby2Vala::TypeKind::CLASS, "int", nullable)
    when "CUInt"
      return Ruby2Vala::RbType.new(Ruby2Vala::TypeKind::CLASS, "uint", nullable)
    when "Int8"
      return Ruby2Vala::RbType.new(Ruby2Vala::TypeKind::CLASS, "int8", nullable)
    when "Int16"
      return Ruby2Vala::RbType.new(Ruby2Vala::TypeKind::CLASS, "int16", nullable)
    when "Int32"
      return Ruby2Vala::RbType.new(Ruby2Vala::TypeKind::CLASS, "int32", nullable)
    when "UInt8"
      return Ruby2Vala::RbType.new(Ruby2Vala::TypeKind::CLASS, "uint8", nullable)
    when "UInt16"
      return Ruby2Vala::RbType.new(Ruby2Vala::TypeKind::CLASS, "uint16", nullable)
    when "UInt32"
      return Ruby2Vala::RbType.new(Ruby2Vala::TypeKind::CLASS, "uint32", nullable)
    when "UInt64"
      return Ruby2Vala::RbType.new(Ruby2Vala::TypeKind::CLASS, "uint64", nullable)
    when "Long"
      return Ruby2Vala::RbType.new(Ruby2Vala::TypeKind::CLASS, "long", nullable)
    when "ULong"
      return Ruby2Vala::RbType.new(Ruby2Vala::TypeKind::CLASS, "ulong", nullable)
    when "SizeT"
      return Ruby2Vala::RbType.new(Ruby2Vala::TypeKind::CLASS, "size_t", nullable)
    when "SSizeT"
      return Ruby2Vala::RbType.new(Ruby2Vala::TypeKind::CLASS, "ssize_t", nullable)
    when "Char"
      return Ruby2Vala::RbType.new(Ruby2Vala::TypeKind::CLASS, "char", nullable)
    when "UChar"
      return Ruby2Vala::RbType.new(Ruby2Vala::TypeKind::CLASS, "uchar", nullable)
     when "Int64", "Integer", "Int"
   result = Ruby2Vala::RbType.int64
 when "int", "GInt"
   result = Ruby2Vala::RbType.int_t
 when "Float", "Double"
   result = Ruby2Vala::RbType.new(Ruby2Vala::TypeKind::FLOAT)

    when "Boolean", "Bool"
      result = Ruby2Vala::RbType.bool
    when "String"
      result = Ruby2Vala::RbType.string
    when "void", "Void"
      result = Ruby2Vala::RbType.new(Ruby2Vala::TypeKind::VOID)
    when "Dynamic", "Object"
      result = Ruby2Vala::RbType.dyn
    when "Array"
      result = Ruby2Vala::RbType.array_of(Ruby2Vala::RbType.dyn)
    when "Hash"
      result = Ruby2Vala::RbType.hash_of(Ruby2Vala::RbType.string, Ruby2Vala::RbType.dyn)
    else
      result = Ruby2Vala::RbType.new(Ruby2Vala::TypeKind::CLASS, t.gsub("::", "."))
    end


    result.is_nullable = nullable
    return result
  end
end
