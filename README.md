# ruby2vala

A lightweight, self-hosting ahead-of-time transpiler that compiles Ruby into idiomatic Vala (and native binaries, shared libraries, `.rbs` type headers, and GObject Introspection `.gir`/`.typelib` extensions).

`ruby2vala` lets you write fast, native GLib/GObject/GTK applications and libraries in Ruby—not just in syntax, but in Vala/GLib spirit—by pairing static type inference, `.rbs` signature overlays, and syntax lowering with a compact `RbValue` dynamic runtime fallback and a Ruby core/stdlib built directly on GIO/GLib.

---

## Core Philosophy

1. **Zero-Overhead Native Types First**: Homogeneous variables, integer locals (`int64`), arrays (`Gee.ArrayList<T>`), hashes (`Gee.HashMap<K, V>`), properties (`attr_reader`/`attr_writer`/`attr_accessor`), and GLib/GObject calls compile directly to unboxed Vala types (`int64`, `double`, `bool`, `string`, `GLib.Object`).
2. **Seamless Dynamic Fallback (`RbValue`)**: Mixed-type collections, dynamic return values, and Ruby blocks seamlessly box/unbox through `RubyRuntime.RbValue` only when static unification widens to `TypeKind.DYNAMIC`.
3. **Full Vala, `.rbs` & GObject Interop**: Write Vala idioms directly in Ruby—use `# @gobject` for GObject subclasses, `# @signal` for GObject signals, `# @delegate` for Vala delegates, `package "..."` for `.vapi`/`.vala`/`pkg-config` dependencies, `T >> expr` for explicit Vala casts, and companion `.rbs` header files for both compiled libraries and uncompiled `.rb` files.
4. **Self-Hosting**: The compiler CLI entry point (`src/main.rb` -> `src/main.vala`), `YardParser.rb`, `ProjectLoader.rb`, `OptionParser.rb`, and `JsonObject.rb` are written in Ruby and bootstrapped via `LEAN=1 ./bin/build.sh`.

---

## Architecture & Directory Map

```text
src/
├── main.rb / main.vala          # Self-hosting CLI (emit, build, run, lib, ext, rbs)
├── ast/
│   ├── RbType.vala              # Static & nullable type model (int64, double, Array<T>, Hash<K,V>, Delegates, RbValue)
│   └── IrNodes.vala             # Intermediate representation (Program, ClassDecl, MethodDecl, Expr, Stmt)
├── parser/
│   ├── PrismLoader.rb/.vala     # Ruby AST lowering via Prism
│   ├── YardParser.rb/.vala      # YARD comment & type parser (# @type, # @param, # @return, # @signal, # @delegate)
│   └── ProjectLoader.rb/.vala   # Multi-file require/require_relative & precompiled stdlib attachment
├── sema/
│   ├── SymbolTable.vala         # Classes, properties, signals, delegates, operator name mapping
│   ├── VapiLoader.vala          # Introspects .vapi packages & public fields via libvala
│   ├── RbsLoader.vala           # Overlays companion .rbs signatures (*rest, kw:, **kwargs, blocks, aliases)
│   ├── TypeAnalyzer.vala        # Multi-pass type inference, overload resolution, return/cast synchronization
│   └── core_inferers/           # Modular call inferers (class, collections, hash, loop, method, properties)
├── codegen/
│   ├── ValaEmitter.vala         # Idiomatic Vala code generator (truthiness, pre-stmts, top-level try/catch)
│   ├── RbsEmitter.vala          # Generates .rbs type headers alongside compiled libraries
│   └── core_call_emitters/      # Specialized emitters (strings, arrays, hashes, loops, core calls)
└── runtime/
    ├── RbValue.vala             # Tagged dynamic union fallback
    ├── RubyRuntime.vala         # Core helpers (string_index, list_index, array_index, json_parse_array, ARGV)
    ├── JsonObject.rb/.vala      # Dynamic JSON traversal & object mapping (JSON.parse)
    └── OptionParser.rb/.vala    # Idiomatic Ruby CLI flag parser
stdlib/
├── io.rb                        # Ruby::IO stream wrapper over GLib Input/Output/IOStream
├── file.rb                      # Ruby::File built on GIO GLib.File
├── dir.rb                       # Ruby::Dir built on GIO GLib.Dir
└── time.rb                      # Ruby::Time built on GLib.DateTime (with +, -, <=>, strftime, iso8601)
samples/
├── test_io_dir.rb               # File, Dir, and IO integration test
├── foo.rb                       # Core language features test
├── test.rb                      # GTK, signals, blocks, regex, splats, kwargs, JSON, shell/env test
├── opts.rb                      # OptionParser CLI flags & rescue test
└── time.rb                      # Time arithmetic, comparisons, parsing, and formatting test
```

---

## Compiler Pipeline

1. **Parse & Lower (`ProjectLoader` -> `PrismLoader` + `YardParser`)**:
   * Parses Ruby via Prism (`prism_bridge.c` + `vapi/prism.vapi`).
   * Extracts YARD annotations (`# @type`, `# @param`, `# @return`, `# @namespace`, `# @gobject`, `# @signal`, `# @delegate`, `# @override`, `# @abstract`).
   * Lowers Ruby constructs (blocks/lambdas, ranges, `for` loops, `begin`/`rescue`/`ensure`, regex globals, `FileTest` queries, operator methods) into `Ruby2Vala.Ir` nodes.
2. **Semantic Analysis (`VapiLoader` + `RbsLoader` + `TypeAnalyzer`)**:
   * **Pass 1**: Introspects external `.vapi` packages and `.vala` source files via `libvala`, registers public fields/properties, disambiguates overloaded methods (`_op_sub`, `_op_sub_1`), and overlays companion `.rbs` header files (for both compiled libraries and uncompiled `.rb` / `sig/*.rbs` files).
   * **Pass 2 / 2.5**: Infers expression and variable types across scopes:
     * Unannotated `x = nil` locals record their initial `AssignStmt` in `Scope.first_decls`, resolve to `T?` upon later assignment, or finalize to `RbValue?` at scope exit.
     * Unannotated empty arrays (`arr = []`) start with `TypeKind.UNKNOWN` element type, adopt the first pushed element's concrete type (`Gee.ArrayList<string>`), or retroactively promote all elements to `RbValue` if mixed types are pushed.
     * Unannotated `attr_reader`/`attr_writer`/`attr_accessor` properties (`TypeKind.UNKNOWN`) inherit the resolved type of their backing `_field` after `initialize` and methods are analyzed.
     * Operator expressions (`+`, `-`, `*`, `/`, `%`, `<<`, `>>`, `<`, `<=`, `>`, `>=`, `<=>`) resolve against class operator methods (`_op_add`, `_op_sub`, `_op_cmp`) with argument-type overload selection and automatic `compare` fallback.
     * Lambda/block bodies synchronize implicit tail returns and explicit `return` statements with the expected delegate signature.
3. **Code Generation (`ValaEmitter` + `RbsEmitter`)**:
   * Emits clean Vala source with `using Gee; using RubyRuntime;`, namespace-scoped delegates, GObject classes/properties/signals, unified Ruby truthiness (`nil` and `false` falsy; `0`, `""`, `[]` truthy), pre-statement temp-var hoisting (`_or_N`, `_match_N`), and top-level `try / catch (GLib.Error)` handling for entry binaries.
   * In `lib` / `rbs` mode, emits a companion `.rbs` file preserving `*rest`, keyword-only parameters, `**kwargs`, `&block` delegates, and `# @vala_name` mappings.

---

## CLI Usage

```bash
# Transpile Ruby to Vala
ruby2vala [emit] <file.rb> [-o out.vala]

# Emit an .rbs type signature file from Ruby source
ruby2vala rbs <file.rb> [-o out.rbs]

# Compile Ruby to a native executable
ruby2vala build <file.rb> [-o binary] [-I include_dir] [--lean|--core]

# Compile and immediately run a Ruby script
ruby2vala run <file.rb> [-I include_dir] [--lean|--core] [-- args...]

# Compile a shared library (.so, .vapi, .rbs, r2v_*.h, .deps, .gir, .typelib)
ruby2vala lib <file.rb> [-o path/to/libname.so]

# Compile and install a GObject Introspection extension into GI_EXTENSION_PATH (~/.local/lib/r2v_gi)
ruby2vala ext <file.rb>
```

* `--lean`: Skips auto-requiring `stdlib/file` and `stdlib/dir` (used for self-hosting `src/main.rb`).
* `--core`: Auto-loads `stdlib/file` and `stdlib/dir` (default for `build` and `run`). Explicit stdlib modules like `Time` are loaded via `require 'time'`.

---

## Ruby-to-Vala Annotations & Idioms

| Ruby Syntax / YARD Tag | Emitted Vala Construct |
| :--- | :--- |
| `# @namespace Foo` | `namespace Foo { ... }` |
| `# @gobject` | `public class Name : GLib.Object` (auto-enabled by `attr_*` / `# @signal`) |
| `# @signal` above `def sig(a)` | `public signal void sig (...)` (or `virtual signal` if body present) |
| `# @delegate Name` above `def fn(x)` | `public delegate RetType Name (...)` |
| `# @type [Type]` | Explicit type for local var, ivar, or `attr_*` (`Type?` for nullable, `NS::Type` normalized to `NS.Type`) |
| `package "gio-2.0"` | Adds `--pkg gio-2.0` to `valac` and introspects VAPI in `VapiLoader` |
| `TargetType >> expr` | Explicit Vala cast `(TargetType) (expr)` |
| `GLib::Seekable.as?(obj)` | Safe Vala dynamic cast `(obj as GLib.Seekable)` |
| `def +(other)` / `def <=>(other)` | Operator methods `_op_add`, `_op_sub`, `_op_cmp` (with overload disambiguation `_1`, `_2`) |
| `JSON.parse(str)` / `# @type [User]` | `RubyRuntime.JsonObject.parse(str)` or typed `Json.gobject_from_data` |
| `OptionParser.new { \|o\| ... }` | Built-in CLI option parser (`o.on`, `opts.parse!`) |
| `sprintf(fmt, ...)` / `fmt % args` | `fmt.printf(...)` or `RubyRuntime.sprintf_*` for dynamic lists |

---

## Building & Rake Tasks

```bash
# Bootstrap src/**/*.rb -> src/**/*.vala, build ./build/ruby2vala, and build stdlib/libruby_runtime.so + .rbs + typelib
rake build

# Build stdlib shared libraries (.so, .vapi, .rbs, .gir, .typelib)
rake r2vl stdlib/file.rb
rake r2vl stdlib/dir.rb
rake r2vl stdlib/time.rb

# Full integration suite (builds compiler, runtime, stdlib, and runs test_io_dir.rb, foo.rb, time.rb, opts.rb, test.rb)
rake all

# Build a GI extension into ~/.local/lib/r2v_gi/ and run it from MRI Ruby via GObjectIntrospection
rake extension bar.rb
rake ruby mri_bar.rb
```

---

## Important Conventions for Contributors & AI Assistants

1. **Pure Ruby in `.rb` Files**: Never mix raw Vala syntax (`out len`, `??`, `new uint8[]`) into `.rb` files; the transpiler handles `out` arguments automatically when the VAPI signature specifies `out`, lowers `a || b` with temporary variable hoisting, and uses `CInt >> val` / `SizeT >> val` for scalar casts.
2. **Never Emit Unprefixed C System Header Names in `-I` Directories**: Library C headers are generated as `r2v_<stem>.h` so `stdlib/time.h` never shadows `<time.h>` during C compilation.
3. **Inspect Actual IR/AST Fields Before Editing `.vala` Files**:
   * `Ir.ClassDecl.fields` is `Gee.ArrayList<Ir.FieldDecl>` (not a `HashMap`); `ClassSymbol.fields` in `SymbolTable.vala` is `Gee.HashMap<string, Ir.FieldDecl>`.
   * `Ir.MethodDecl` has `is_static`, `is_virtual`, `is_override`, `is_abstract`, `is_signal`, `is_delegate`, `is_constructor`, `can_throw`, and `emit_name`.
   * Instance variable reads (`@ivar`) lower to `Ir.VarRefExpr` (there is no `InstanceVarRefExpr`).
   * `ValaEmitter.CallEmitter.Context` exposes `ctx.call`, `ctx.rkind`, `ctx.rcode`, `ctx.emitter` (the receiver expression is `ctx.call.receiver`).
   * `Gee.ArrayList<string>.to_array()` in `libgee` is not `NULL`-terminated; use `RubyRuntime.to_strv(list)` when passing `string[]` to `GLib.Process.spawn_sync` or `string.joinv`.
4. **Never Mutate `Gee.HashMap` During Iteration**: Always snapshot keys before modifying entries (`_stamp == _map._stamp` assertion in `libgee`).
5. **Always Verify Regression Targets**: Any compiler change must keep `src/main.rb` (self-host), `stdlib/file.rb`, `stdlib/dir.rb`, `stdlib/time.rb`, `test_io_dir.rb`, `foo.rb`, `time.rb`, `opts.rb`, and `test.rb` compiling and passing (`rake all`).


