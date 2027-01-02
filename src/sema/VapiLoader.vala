namespace Ruby2Vala.Sema {
  public class VapiLoader {
    public static void init() {
      // ...
      // Core IFace registers
      // ...

      // class register that deals with methods
      new CoreMethodsClassRegister();

      // class register that deals with properties
      new CorePropertiesClassRegister();

      // class register that deals with signals
      new CoreSignalsClassRegister();

      // ...
      // Core NameSpace Walkers
      // ...

      new CoreNsWalker();
    }

    private class SilentValaReport : Vala.Report {
      public override void warn (Vala.SourceReference? source, string message) {
      }

      public override void err (Vala.SourceReference? source, string message) {
        this.errors++;
      }

    }

     public static void load_packages_into (Gee.List<string> packages, SymbolTable symtab_) {
       symtab = symtab_;

      var ctx = new Vala.CodeContext();
      ctx.report = new SilentValaReport();
      Vala.CodeContext.push(ctx);

      // Always include core packages needed by stdlib .vapis
      ctx.add_external_package("glib-2.0");
      ctx.add_external_package("gobject-2.0");
      ctx.add_external_package("gio-2.0");
      ctx.add_external_package("gee-0.8");

      if (Environment.get_variable("R2V_NO_RUNTIME_VAPI") != "1" &&
          FileUtils.test("stdlib/ruby_runtime.vapi", FileTest.IS_REGULAR)) {
        ctx.add_source_filename("stdlib/ruby_runtime.vapi");
      }

      var vala_files = new Gee.ArrayList<string> ();
      foreach (var pkg in packages) {
        if (pkg.has_suffix(".vapi") && FileUtils.test(pkg, FileTest.IS_REGULAR)) {
          ctx.add_source_filename(pkg);
        }
        else if (pkg.has_suffix(".vala") && FileUtils.test(pkg, FileTest.IS_REGULAR)) {
          vala_files.add(pkg);
        }
        else {
          ctx.add_external_package(pkg);
        }
      }

      var parser = new Vala.Parser();
      parser.parse(ctx);
      ctx.check();
      walk_namespace(ctx.root, symtab);
      Vala.CodeContext.pop();

      if (vala_files.size > 0) {
        var vctx = new Vala.CodeContext();
        vctx.report = new SilentValaReport();
        Vala.CodeContext.push(vctx);
        vctx.add_external_package("glib-2.0");
        vctx.add_external_package("gobject-2.0");
        vctx.add_external_package("gio-2.0");
        vctx.add_external_package("gee-0.8");
        if (FileUtils.test("vapi", FileTest.IS_DIR)) {
          vctx.vapi_directories = { "vapi" };
          vctx.add_external_package("prism");
        }
        if (Environment.get_variable("R2V_NO_RUNTIME_VAPI") != "1" &&
            FileUtils.test("stdlib/ruby_runtime.vapi", FileTest.IS_REGULAR)) {
          vctx.add_source_filename("stdlib/ruby_runtime.vapi");
        }
        foreach (var vf in vala_files) {
          vctx.add_source_filename(vf);
        }
        var vparser = new Vala.Parser();
        vparser.parse(vctx);
        vctx.check();
        walk_namespace(vctx.root, symtab);
        Vala.CodeContext.pop();
      }


      foreach (var csym in symtab.classes.values) {
        if (!csym.decl.is_external) continue;
        foreach (var m in csym.decl.methods) {
          foreach (var p in m.params) {
            if (p.rb_type.class_name != null && symtab.delegates.has_key(p.rb_type.class_name)) {
              p.rb_type.kind = TypeKind.DELEGATE;
              m.block_param_name = p.name;
            }
          }
        }
      }

      if (Environment.get_variable("R2V_NO_RUNTIME_VAPI") != "1" &&
          FileUtils.test("stdlib/ruby_runtime.rbs", FileTest.IS_REGULAR)) {
        RbsLoader.load_rbs_file("stdlib/ruby_runtime.rbs", symtab);
      }

      foreach (var pkg in packages) {
        if (pkg.has_suffix(".vapi")) {
          var rbs_path = pkg.substring(0, pkg.length - 5) + ".rbs";
          RbsLoader.load_rbs_file(rbs_path, symtab);
        }
      }
    }


    public struct NsWalkerContext {
      public Vala.Namespace ns;
      public SymbolTable symtab;
      public string? name;
      public string full_name;
    }

    public class NsWalker : Object {
      public static GLib.GenericArray<NsWalker> walkers {
        get; set; default=new GLib.GenericArray<NsWalker>();
      }
      public class NsWalker singleton;
      public string? description {get; set;}

      construct {
        singleton = this;
        _walkers.add(this);
      }

      public NsWalker(string? desc=null) {
        Object(description : desc);
      }

      public virtual signal void walk(NsWalkerContext ctx) {

      }

    }

    public class CoreNsWalker : NsWalker {
      construct {
        walk.connect((ctx) => {
          if (ctx.name!=null) {
            if (ctx.name.length > 0) {
              register_vala_namespace_funcs(ctx.ns, ctx.full_name, ctx.symtab);
            }
          }

          // Inside VapiLoader.walk_namespace:
          foreach (var vd in ctx.ns.get_delegates()) {
            var raw_full = vd.get_full_name();

            if (raw_full == null) continue;
            var full_name = raw_full.has_prefix(".") ? raw_full.substring(1) : raw_full;

            var ir_del = new Ir.MethodDecl();
            ir_del.name = full_name;
            ir_del.is_delegate = true;
            ir_del.delegate_type_name = full_name;
            ir_del.return_explicit = true;
            ir_del.return_type = map_vala_data_type(vd.return_type);

            foreach (var vp in vd.get_parameters()) {
              // Inside CoreSignalsClassRegister (vs.get_parameters ()) and CoreNsWalker (vd.get_parameters ())
              var ir_p = new Ir.ParamDecl ();
              ir_p.name = vp.name;
              ir_p.is_explicit = true;
              ir_p.rb_type = map_vala_data_type (vp.variable_type);
              ir_p.direction = map_vala_direction (vp.direction);

              ir_del.params.add(ir_p);
            }
            ctx.symtab.delegates[full_name] = ir_del;
          }
          
          var symtab = ctx.symtab;

          foreach (var en in ctx.ns.get_enums()) {
            var raw_full = en.get_full_name();
            if (raw_full == null) continue;
            string full_name = raw_full.has_prefix(".") ? raw_full.substring(1) : raw_full;
            string short_name = en.name;
            var enum_type = new RbType(TypeKind.CLASS, full_name);

            var decl = new Ir.ClassDecl();
            decl.name = full_name;
            decl.is_external = true;

            var csym = new ClassSymbol(decl);
   
            csym.is_enum = true;
            foreach (var val in en.get_values()) {
              var fd = new Ir.FieldDecl();
              fd.name = val.name;
              fd.rb_type = enum_type.copy();
              csym.fields[val.name] = fd;

              var pd = new Ir.PropertyDecl();
              pd.name = val.name;
              pd.rb_type = enum_type.copy();
              pd.has_getter = true;
              csym.properties[val.name] = pd;
            }

            ctx.symtab.classes[full_name] = csym;
            if (!ctx.symtab.classes.has_key(short_name)) {
              ctx.symtab.classes[short_name] = csym;
            }
          }
          
          foreach (var st in ctx.ns.get_structs()) {
            var raw_full = st.get_full_name();
            if (raw_full == null) continue;
            string full_name = raw_full.has_prefix(".") ? raw_full.substring(1) : raw_full;
            string short_name = st.name;

            var decl = new Ir.ClassDecl();
            decl.name = full_name;
            decl.is_external = true;

            var csym = new ClassSymbol(decl);
            csym.is_struct = true;

            foreach (var vf in st.get_fields()) {
              if (vf.access != Vala.SymbolAccessibility.PUBLIC) continue;
              var ftype = map_vala_data_type(vf.variable_type);

              var fd = new Ir.FieldDecl();
              fd.name = vf.name;
              fd.rb_type = ftype.copy();
              csym.fields[vf.name] = fd;
              decl.fields.add(fd);


              var pd = new Ir.PropertyDecl();
              pd.name = vf.name;
              pd.rb_type = ftype.copy();
              pd.has_getter = true;
              pd.has_setter = true;
              csym.properties[vf.name] = pd;
            }

            foreach (var m in st.get_methods()) {
              if (m.access != Vala.SymbolAccessibility.PUBLIC) continue;
              var ir_m = build_ir_method_from_vala(m, false, full_name);
              csym.methods[ir_m.name] = ir_m;
            }

            ctx.symtab.classes[full_name] = csym;
            //ctx.symtab.classes[full_name] = csym;
            // Do NOT register unqualified short_name for external structs/enums,
            // otherwise e.g. `X.Window` collides with user-defined `class Window`!
            if (!ctx.symtab.classes.has_key(short_name)) {
              //ctx.symtab.classes[short_name] = csym;
            }
          }



          foreach (var cl in ctx.ns.get_classes()) {
            register_vala_class(cl, ctx.symtab);
          }

          foreach (var iface in ctx.ns.get_interfaces()) {
            register_vala_interface(iface, ctx.symtab);
          }


          foreach (var sub_ns in ctx.ns.get_namespaces()) {
            walk_namespace(sub_ns, ctx.symtab);
          }
        });
      }
    }

    private static void walk_namespace (Vala.Namespace ns, SymbolTable symtab) {
      var raw_ns = ns.get_full_name();
      string? ns_name =null;

      if (raw_ns != null && raw_ns.length > 0) {
        ns_name = raw_ns.has_prefix(".") ? raw_ns.substring(1) : raw_ns;
      }

      var ctx = NsWalkerContext() {
        name      = ns_name,
        full_name = raw_ns,
        symtab    = symtab,
        ns        = ns
      };

      foreach (var w in NsWalker.walkers) {
        w.walk(ctx);
      }
    }

    private static void register_vala_namespace_funcs (Vala.Namespace ns, string ns_name, SymbolTable symtab) {
      var methods = ns.get_methods();

      if (methods.size == 0) return;

      ClassSymbol csym;


      if (symtab.classes.has_key(ns_name)) {
        csym = symtab.classes[ns_name];
      }
      
      else {
        var ir_ns = new Ir.ClassDecl();
        ir_ns.name = ns_name;
        ir_ns.is_external = true;
        csym = new ClassSymbol(ir_ns);
        symtab.classes[ns_name] = csym;
      }

      foreach (var m in methods) {
        if (m.access != Vala.SymbolAccessibility.PUBLIC) continue;
        var ir_m = build_ir_method_from_vala(m, true);
        csym.methods[ir_m.name] = ir_m;
        csym.decl.methods.add(ir_m);
      }
    }

    private static Ir.MethodDecl build_ir_method_from_vala (Vala.Method m, bool force_static = false, string? declaring_class = null) {
      var ir_m = new Ir.MethodDecl();
      
      ir_m.is_async = m.coroutine;
      ir_m.is_virtual = m.is_virtual;
      ir_m.is_abstract = m.is_abstract;

      
      ir_m.name = m.name;
      ir_m.declaring_class = declaring_class;

      var err_types = new Vala.ArrayList<Vala.DataType> ();
      m.get_error_types(err_types);
      ir_m.can_throw = (err_types.size > 0);


      ir_m.is_static = force_static || (m.binding == Vala.MemberBinding.STATIC);
      ir_m.is_constructor = (m is Vala.CreationMethod);
      ir_m.return_explicit = true;
      ir_m.return_type = map_vala_data_type(m.return_type);

      foreach (var tp in m.get_type_parameters ()) {
        ir_m.generic_params.add (tp.name);
      }

      foreach (var vp in m.get_parameters()) {
        if (vp.ellipsis) {
          ir_m.has_varargs = true;
          continue;
        }

        var ir_p = new Ir.ParamDecl();
        ir_p.name = vp.name;
        ir_p.is_explicit = true;
        ir_p.rb_type = map_vala_data_type(vp.variable_type);
        if (vp.variable_type is Vala.DelegateType ||
            (ir_p.rb_type.class_name != null && symtab.delegates.has_key(ir_p.rb_type.class_name))) {
          ir_p.rb_type.kind = TypeKind.DELEGATE;
        }
        if (ir_p.rb_type.kind == TypeKind.DELEGATE) {
          ir_m.block_param_name = ir_p.name;
        }




        if (declaring_class != null && declaring_class.has_prefix("RubyRuntime.") &&
            ir_p.name == "args" && ir_p.rb_type.kind == TypeKind.ARRAY) {
          ir_p.is_rest = true;
        }

        if (vp.direction == Vala.ParameterDirection.OUT) {
          ir_p.direction = Ir.ParamDirection.OUT;
        }
        else if (vp.direction == Vala.ParameterDirection.REF) {
          ir_p.direction = Ir.ParamDirection.REF;
        }
        ir_m.params.add(ir_p);

      }
      return ir_m;
    }

    public struct ClassRegisterContext {
      public unowned string full_name;
      // ...
      public unowned Vala.ObjectTypeSymbol cl;
      // ...
      public unowned SymbolTable symtab;
      public unowned Ir.ClassDecl ir_cls;
      public unowned ClassSymbol csym;
    }

    public class ClassRegister : Object {
      public class ClassRegister singleton;
      public static new GLib.GenericArray<ClassRegister> registers {get; default = new GLib.GenericArray<ClassRegister>();}
      public string description {get; construct set;}
      construct {
        _registers.add((ClassRegister)this);
      }
      public ClassRegister.with_desc(string? desc=null) {
        Object(description: desc);
      }

      public signal void register(unowned ClassRegisterContext ctx);

    }

    public class CoreSignalsClassRegister : ClassRegister {
      construct {
        register.connect((ctx)=>{
          // 3. Index public GObject signals (so subclasses overriding `destroy`, `delete_event`, etc. get `override`)
          foreach (var vs in ctx.cl.get_signals()) {
            if (vs.access != Vala.SymbolAccessibility.PUBLIC) continue;

            var ir_sig = new Ir.MethodDecl();
            ir_sig.name = vs.name;
            ir_sig.declaring_class = ctx.full_name;     // <-- sets "Gtk.Widget"
            ir_sig.is_signal = true;
            // ...
            ir_sig.is_virtual = true;
            ir_sig.return_explicit = true;
            ir_sig.return_type = map_vala_data_type(vs.return_type);

            foreach (var vp in vs.get_parameters()) {
              // Inside CoreSignalsClassRegister (vs.get_parameters ()) and CoreNsWalker (vd.get_parameters ())
              var ir_p = new Ir.ParamDecl ();
              ir_p.name = vp.name;
              ir_p.is_explicit = true;
              ir_p.rb_type = map_vala_data_type (vp.variable_type);
              ir_p.direction = map_vala_direction (vp.direction);
              ir_sig.params.add(ir_p);
              
              
            }

            ctx.csym.signals[ir_sig.name] = ir_sig;
          }
        });
      }
    }

    public class CoreMethodsClassRegister : ClassRegister {
      construct {
        register.connect((ctx) => {
          foreach (var m in ctx.cl.get_methods()) {
            var ir_m = build_ir_method_from_vala(m, false, ctx.full_name);

            if (ir_m.is_static) {
              ctx.csym.static_methods[ir_m.name] = ir_m;

              if (ir_m.name.has_prefix("_rb_static_")) {
                var ruby_alias = ir_m.name.substring(11);
                ir_m.emit_name = ir_m.name;
                ctx.csym.static_methods[ruby_alias] = ir_m;
              }
            }
            else {
              ctx.csym.methods[ir_m.name] = ir_m;
            }

            ctx.ir_cls.methods.add(ir_m);
          }
        });
      }
    }


    public class CorePropertiesClassRegister : ClassRegister {
      construct {
        register.connect((ctx)=>{
          // 2. Index public GObject properties (e.g., Gtk.Window.title -> string)
          foreach (var vp in ctx.cl.get_properties()) {
            if (vp.access != Vala.SymbolAccessibility.PUBLIC) continue;

            var ir_prop = new Ir.PropertyDecl();
            ir_prop.name = vp.name;
            ir_prop.rb_type = map_vala_data_type(vp.property_type);
            ir_prop.has_getter = (vp.get_accessor != null);
            ir_prop.has_setter = (vp.set_accessor != null);

            ctx.csym.properties[ir_prop.name] = ir_prop;
            ctx.ir_cls.properties.add(ir_prop);
            //stdout.printf(@"property: - get - $(ctx.full_name) . $(ir_prop.name)\n");
          }
        });
      }
    }

    private static SymbolTable symtab;

    private static void register_vala_class (Vala.Class cl, SymbolTable symtab_) {
      symtab = symtab_;
      var raw_full = cl.get_full_name();

      if (raw_full == null) return;
      var full_name = raw_full.has_prefix(".") ? raw_full.substring(1) : raw_full;



      var ir_cls = new Ir.ClassDecl();
      ir_cls.name = full_name;
      ir_cls.is_gobject = true;
      ir_cls.is_external = true;
      


      // Record Vala superclass chain (e.g., Gtk.Window -> Gtk.Bin -> Gtk.Container -> Gtk.Widget)
      // Record Vala superclass chain (e.g., Gtk.Window -> Gtk.Bin -> Gtk.Container -> Gtk.Widget)
      if (cl.base_class != null) {
        var sup_name = cl.base_class.get_full_name();
        if (sup_name.has_prefix(".")) sup_name = sup_name.substring(1);
        int lt = sup_name.index_of("<");
        if (lt > 0) sup_name = sup_name.substring(0, lt);
        ir_cls.super_class = sup_name;
      }

      foreach (var iface_dt in cl.get_interfaces()) {
        var iname = iface_dt.to_string();
        if (iname.has_prefix(".")) iname = iname.substring(1);
        int lt = iname.index_of("<");
        if (lt > 0) iname = iname.substring(0, lt);

        if (!ir_cls.interfaces.contains(iname)) {
          ir_cls.interfaces.add(iname);
        }
      }



      var csym   = new ClassSymbol(ir_cls);

      if (full_name.has_prefix("RubyRuntime.")) {
        var short_name = full_name.substring(12);
        if (!short_name.contains(".") && !symtab.classes.has_key(short_name)) {
          ir_cls.namespace_name = "RubyRuntime";
          symtab.classes[short_name] = csym;
        }
      }
      

      symtab.classes[full_name] = csym;

      // Expose `Ruby.File` as `File`, `Ruby.Dir` as `Dir`, `Ruby.IO` as `IO`
      // while keeping `ir_cls.name = "Ruby.File"` so Vala types emit `Ruby.File` unambiguously
      if (full_name.has_prefix("Ruby.")) {
        var short_name = full_name.substring(5);
        if (!symtab.classes.has_key(short_name)) {
          symtab.classes[short_name] = csym;
        }
        if (!short_name.contains(".")) {
          ir_cls.namespace_name = "Ruby";
        }
      }

      
      if (full_name == "RubyRuntime.OptionParser") {
        ir_cls.namespace_name = "RubyRuntime";
        symtab.classes["OptionParser"] = csym;
      }

      foreach (var vf in cl.get_fields()) {
        if (vf.access != Vala.SymbolAccessibility.PUBLIC) continue;
        var ftype = map_vala_data_type(vf.variable_type);

        var fd = new Ir.FieldDecl();
        fd.name = vf.name;
        fd.is_static = (vf.binding == Vala.MemberBinding.STATIC);
        fd.rb_type = ftype.copy();
        csym.fields[vf.name] = fd;

        var pd = new Ir.PropertyDecl();
        pd.name = vf.name;
        pd.rb_type = ftype.copy();
        pd.has_getter = true;
        pd.has_setter = true;
        csym.properties[vf.name] = pd;
      }


      var ctx = ClassRegisterContext() {
        ir_cls = ir_cls,
        csym = csym,
        full_name = full_name,
        symtab = symtab,
        cl = cl
      };

      foreach (var r in ClassRegister.registers) {
        r.register(ctx);
      }
    }

    private static void register_vala_interface (Vala.Interface cl, SymbolTable symtab_) {
      symtab = symtab_;
      var raw_full = cl.get_full_name();

      if (raw_full == null) return;
      var full_name = raw_full.has_prefix(".") ? raw_full.substring(1) : raw_full;

      var ir_cls = new Ir.ClassDecl();
      ir_cls.name = full_name;
      ir_cls.is_gobject = false;//true;
      ir_cls.is_external = true;

      ir_cls.is_interface = true;



      foreach (var req_dt in cl.get_prerequisites()) {
        var rname = req_dt.to_string();

        if (rname.has_prefix("."))  rname = rname.substring(1);

        if (!ir_cls.interfaces.contains(rname)) {
          ir_cls.interfaces.add(rname);
        }
      }
      
      foreach (var iface_dt in cl.get_interfaces()) {
        var iname = iface_dt.to_string();
        if (iname.has_prefix(".")) iname = iname.substring(1);
        int lt = iname.index_of("<");
        if (lt > 0) iname = iname.substring(0, lt);

        if (!ir_cls.interfaces.contains(iname)) {
          ir_cls.interfaces.add(iname);
        }
      }



      var csym   = new ClassSymbol(ir_cls);
      csym.is_interface = true;
      symtab.classes[full_name] = csym;

      if (full_name.has_prefix("RubyRuntime.")) {
        var short_name = full_name.substring(12);
        if (!short_name.contains(".") && !symtab.classes.has_key(short_name)) {
          ir_cls.namespace_name = "RubyRuntime";
          symtab.classes[short_name] = csym;
        }
      }


      foreach (var vf in cl.get_fields()) {
        if (vf.access != Vala.SymbolAccessibility.PUBLIC) continue;
        var ftype = map_vala_data_type(vf.variable_type);

        var fd = new Ir.FieldDecl();
        fd.name = vf.name;
        fd.is_static = (vf.binding == Vala.MemberBinding.STATIC);
        fd.rb_type = ftype.copy();
        csym.fields[vf.name] = fd;

        var pd = new Ir.PropertyDecl();
        pd.name = vf.name;
        pd.rb_type = ftype.copy();
        pd.has_getter = true;
        pd.has_setter = true;
        csym.properties[vf.name] = pd;
      }


      var ctx = ClassRegisterContext() {
        ir_cls = ir_cls,
        csym = csym,
        full_name = full_name,
        symtab = symtab,
        cl = cl
      };

      foreach (var r in ClassRegister.registers) {
        r.register(ctx);
      }
    }

    private static Ir.ParamDirection map_vala_direction (Vala.ParameterDirection dir) {
      if (dir == Vala.ParameterDirection.OUT) return Ir.ParamDirection.OUT;

      if (dir == Vala.ParameterDirection.REF) return Ir.ParamDirection.REF;
      return Ir.ParamDirection.IN;
    }

    private static RbType map_vala_data_type (Vala.DataType? dt) {
      if (dt == null || dt is Vala.VoidType) return new RbType(TypeKind.VOID);

      var type_str = dt.to_string();

      if (type_str.has_prefix("."))  type_str = type_str.substring(1);

      bool nullable = dt.nullable;

      if (type_str.has_suffix("?")) {
        nullable = true;
        type_str = type_str.substring(0, type_str.length - 1);
      }

      if (dt is Vala.DelegateType) {
        return new RbType(TypeKind.DELEGATE, type_str, nullable);
      }


      if (dt is Vala.UnresolvedType) {
        var ut = (Vala.UnresolvedType) dt;
        var uname = ut.unresolved_symbol != null ? ut.unresolved_symbol.to_string() : dt.to_string();
        if (uname != null && uname.length > 0) {
          if (uname.has_prefix(".")) uname = uname.substring(1);
          return new RbType(TypeKind.CLASS, uname, dt.nullable);
        }
      }


      if (type_str == "RubyRuntime.RbValue" || type_str == "RbValue") {
        var dyn = RbType.dyn();
        dyn.is_nullable = nullable;
        return dyn;
      }
      else

      if (dt is Vala.DelegateType) {
        return new RbType(TypeKind.DELEGATE, type_str, nullable);
      }


      RbType res;

      if (type_str.has_prefix("Gee.ArrayList<") && dt.get_type_arguments().size > 0) {
        var elem_dt = dt.get_type_arguments().get(0);
        res = RbType.array_of(map_vala_data_type(elem_dt));
      }

      else if (dt is Vala.ArrayType) {
        var arr_dt = (Vala.ArrayType) dt;
        res = RbType.vala_array_of(map_vala_data_type(arr_dt.element_type));
      }
      else if (type_str == "string") {
        res = RbType.string();
      }
      else if (type_str == "bool") {
        res = RbType.bool();
      }
      else if (type_str == "int" || type_str == "int64" || type_str == "long" || type_str == "uint" || type_str == "size_t" || type_str == "ssize_t") {
        res = RbType.int64();
      }
      else if (type_str == "double" || type_str == "float") {
        res = new RbType(TypeKind.FLOAT);
      }
      
      else {
        
        res = new RbType(TypeKind.CLASS, type_str);
      }

      if (!dt.value_owned && (dt is Vala.ArrayType || res.kind == TypeKind.CLASS || res.kind == TypeKind.STRING)) {
        res.is_unowned = true;
      }


      res.is_nullable = nullable;
      return res;
    }

  }
}
