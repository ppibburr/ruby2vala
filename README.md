# Ruby2Vala (`ruby2vala`)

**Write idiomatic Ruby. Compile to native C/GObject binaries, shared libraries, and `.gir`/`.typelib` bindings via Vala.**

`ruby2vala` is a self-hosted ahead-of-time Ruby-to-Vala transpiler powered by the official Ruby `Prism` parser, a multi-pass static type inference & unification engine, YARD & `.rbs` type overlays, and direct GObject Introspection (`.vapi` / `.gir` / `.typelib`) interoperability.

---

## Key Highlights

- **Self-Hosted Compiler**: The CLI driver (`src/main.rb`) and YARD metadata parser (`src/parser/YardParser.rb`) are written in Ruby and bootstrapped by `ruby2vala` itself.
- **Zero-Overhead Native Types**: Infers static `int64`, `double`, `bool`, `string`, `Gee.ArrayList<T>`, `Gee.HashMap<K, V>`, and GObject classes, falling back to boxed `RubyRuntime.RbValue` only when heterogeneous types meet.
- **Direct GObject & C Library Interop**: Introspects `.vapi` packages (`gtk+-3.0`, `gio-2.0`, `json-glib-1.0`, `posix`, etc.) at compile time—no FFI wrappers or glue code required.
- **Native Shared Libraries & Bindings**: Compiles Ruby libraries (`ruby2vala lib`) straight into `lib<name>.so`, `<name>.vapi`, `<name>.rbs`, `<name>.deps`, and `<Namespace>-0.1.typelib` for consumption from Vala, C, Python (PyGObject), or GJS.

---

## Quick Start

### Prerequisites
- `valac` (`>= 0.56`), `meson`, `ninja`, `g-ir-compiler` (`gobject-introspection`)
- GLib / GIO / Gee (`glib-2.0`, `gio-2.0`, `gee-0.8`, `json-glib-1.0`)
- Ruby (`>= 3.3` with `prism` gem and `rake`)

### Build & Run Full Test Suite
```bash
# Compile the compiler binary (./build/ruby2vala)
./bin/build.sh

# Build runtime, stdlib (.so/.vapi/.rbs/.typelib), bootstrap self-hosted files, and run all tests
rake all
```

### CLI Commands
```bash
# Transpile Ruby to Vala source on stdout (or -o out.vala)
./build/ruby2vala emit app.rb

# Compile an executable binary
./build/ruby2vala build app.rb -o app

# Compile and execute immediately (forward runtime args after `--`)
./build/ruby2vala run app.rb -- -o report.txt -v

# Build a native shared library + .vapi + .rbs + .gir/.typelib
./build/ruby2vala lib stdlib/csv.rb

# Emit RBS type signatures only
./build/ruby2vala rbs stdlib/csv.rb
```

---

## Architecture Overview

```text
Ruby Source (.rb) + YARD (# @param, # @yield, # @type) + .rbs Overlays
        │
        ▼
┌───────────────────────────────┐
│  1. Parser (Prism + C Bridge) │  src/parser/PrismLoader.vala, YardParser.rb
└───────────────┬───────────────┘
                ▼
┌───────────────────────────────┐
│  2. Semantic Analyzer         │  src/sema/TypeAnalyzer.vala, VapiLoader.vala, RbsLoader.vala
│     - Pass 1: VAPI & Classes  │  src/sema/core_inferers/* (string, hash, collections, loops)
│     - Pass 2/2.5: Unification │  src/language_features/* (method, regex, exceptions, etc.)
│     - Delegate & Block Synth  │
└───────────────┬───────────────┘
                ▼
┌───────────────────────────────┐
│  3. Codegen (Vala + RBS)      │  src/codegen/ValaEmitter.vala, RbsEmitter.vala
└───────────────┬───────────────┘
                ▼
   valac + g-ir-compiler ──▶ Native Binary / lib*.so + .vapi + .rbs + .typelib
```

---

## Supported Language Features

- **Classes, Inheritance & Interfaces**: Open-class reopening, automatic `virtual`/`override`/`new` resolution, `super` forwarding, `attr_reader` / `attr_writer` / `attr_accessor`, class variables (`@@cvar`), and `# @namespace`.
- **Generics & Operator Overloading**: Generic classes/methods (`# @generic [T]`), `method(:fn).generic_call(Type, arg)`, and custom operators (`+`, `-`, `*`, `/`, `%`, `<=>` deriving `<`, `<=`, `>`, `>=`, `==`, `!=`).
- **Blocks, `yield` & First-Class `Method`s**:
  - Signature-cached `R2VBlock_<Sig>` delegates from `# @yield [Args...] -> Ret` **or** automatic parameter & return type inference from unannotated `yield` and `block.call(...)` call sites.
  - `method(:fn)`, `Method(:fn)`, bound `obj.method(:m)`, typed local delegate variables (`m = method(:fn)`), `.arity`, `.call(...)`, and GObject signal `.connect { |sender, ...| ... }`.
- **Control Flow & Exceptions**: `if`/`elsif`/`else`, `unless`, short-circuiting `&&` / `||` / ternary `?:`, `case`/`when`, `while`/`until`, `for..in`, inclusive/exclusive ranges, splats (`*args`), keyword args & `**kwargs`, and `begin`/`rescue`/`ensure`/`retry`.
- **JSON Serialization**: `# @gobject` / `Json.Serializable` classes with `obj.to_json` and `# @type [MyModel] JSON.parse(str)`.
## Type Annotations (YARD & `.rbs`)

`ruby2vala` infers most local variables, return types, and block signatures automatically. Use YARD tags or companion `.rbs` files (`foo.rbs` or `sig/foo.rbs`) when defining public library APIs, generics, or GObject contracts:

| Tag / Syntax | Example | Effect in Vala |
| :--- | :--- | :--- |
| `# @param name [Type]` | `# @param count [Integer]` | Typed parameter (`int64 count`) |
| `# @return [Type]` | `# @return [Array<String>]` | Explicit return type (`Gee.ArrayList<string>`) |
| `# @yield [Args] -> Ret` | `# @yield [String] -> Integer` | Synthesizes `R2VBlock_string_int64` delegate |
| `# @type [Type]` | `# @type [Hash<String, Integer>]` | Explicit local/ivar type (`Gee.HashMap<string, int64?>`) |
| `# @generic [T]` | `# @generic [T]` | Generic class or method `<T>` |
| `# @namespace Name` | `# @namespace Ruby` | Wraps class/method in `namespace Ruby { ... }` |
| `# @gobject` / `# @signal` | `# @signal clicked` | Derives `GLib.Object` / emits GObject `signal` |
| `package "pkg-name"` | `package "gtk+-3.0"` | Introspects `.vapi` and links `--pkg gtk+-3.0` |

---

## Standard Library (`stdlib/`)

All stdlib modules are written in Ruby, compiled to native shared libraries (`lib*.so`) with generated `.vapi`, `.rbs`, `.deps`, and `.typelib` files, and auto-linked via `require "<name>"`:

| Module | Source | Artifacts | Capabilities |
| :--- | :--- | :--- | :--- |
| **`File`** | `stdlib/file.rb` | `libfile.so`, `file.vapi`, `file.rbs` | `read`, `write`, `exist?`, `size`, `basename`, `dirname`, `extname`, `join`, `delete` |
| **`Dir`** | `stdlib/dir.rb` | `libdir.so`, `dir.vapi`, `dir.rbs` | `entries`, `foreach`, `pwd`, `chdir`, `mkdir`, `rmdir`, `exist?` |
| **`Time`** | `stdlib/time.rb` | `libtime.so`, `time.vapi`, `time.rbs` | `now`, `at`, `utc`, `to_i`, `to_f`, `+`, `-`, `<=>` comparisons |
| **`StringIO`** | `stdlib/stringio.rb` | `libstringio.so`, `stringio.vapi`, `RubyStringio-0.1.typelib` | `open`, `read`, `write`, `puts`, `gets`, `each_line`, `seek`, `rewind`, `eof?`, `close` |
| **`Base64`** | `stdlib/base64.rb` | `libbase64.so`, `base64.vapi`, `RubyBase64-0.1.typelib` | `encode64`, `decode64`, `strict_encode64`, `strict_decode64`, `urlsafe_encode64`, `urlsafe_decode64` |
| **`CSV`** | `stdlib/csv.rb` | `libcsv.so`, `csv.vapi`, `RubyCsv-0.1.typelib` | RFC 4180 `parse`, `parse_line`, `generate`, `generate_line`, `read`, `foreach`, `CSVWriter` |
| **`OptionParser`** | `src/runtime/OptionParser.vala` | Built into `libruby_runtime.so` | Idiomatic `OptionParser.new { \|o\| o.on(...) }` CLI flag parsing |

---

## Repository Layout

```text
├── bin/build.sh                  # Meson + Ninja build script for ./build/ruby2vala
├── meson.build                   # Vala sources & C Prism bridge build config
├── Rakefile                      # Tasks: build, runtime, stdlib, emit_r2v, test, all, execute
├── src/
│   ├── main.rb / main.vala       # Self-hosted CLI entrypoint (emit, build, run, lib, ext, rbs)
│   ├── ast/                      # RbType.vala, IrNodes.vala
│   ├── parser/                   # PrismLoader.vala, ProjectLoader.vala, YardParser.rb/.vala, prism_bridge.c
│   ├── sema/                     # TypeAnalyzer.vala, Scope.vala, SymbolTable.vala, VapiLoader.vala, RbsLoader.vala
│   │   └── core_inferers/        # string.vala, hash.vala, collections.vala, loop.vala, lambda.vala, properties.vala
│   ├── language_features/        # method.vala, regex.vala, exceptions.vala, hash.vala, cast.vala, process.vala, shell_env.vala
│   ├── codegen/                  # ValaEmitter.vala, RbsEmitter.vala, core_call_emitters/*
│   └── runtime/                  # RbValue.vala, RubyRuntime.vala, JsonObject.vala, OptionParser.vala
├── stdlib/                       # Compiled stdlib .rb sources + generated .so/.vapi/.rbs/.typelib
├── samples/                      # End-to-end sample apps (GTK3, JSON, Time, OptionParser, blocks)
└── test/
    ├── language_features/        # test_yield_blocks.rb, test_methods.rb, test_exceptions.rb, etc.
    ├── emitters/                 # test_strings.rb, test_collections.rb, test_loops.rb, etc.
    ├── sema/                     # test_type_unification.rb, test_operators_generics.rb
    ├── parser/                   # test_parser_constructs.rb
    └── stdlib/                   # test_stringio.rb, test_base64.rb, test_csv.rb
```

---

## Roadmap & Next Steps

1. **More Standard Library Modules**:
   - `stdlib/pathname.rb` (`Pathname` wrapping `GLib.File` / `File` / `Dir` with `/` path joining, `read`, `write`, `children`, `relative_path_from`)
   - `stdlib/set.rb` (`Set<T>` wrapping `Gee.HashSet<T>` with `add`, `include?`, `union` `|`, `intersection` `&`, `difference` `-`, `each`)
   - `stdlib/uri.rb` (`URI.parse`, `URI.encode_www_form_component`, `URI.decode_www_form_component` backed by `GLib.Uri`)
2. **Modules & Mixins**:
   - `module Foo` + `include` / `extend` lowered to Vala interfaces with default implementations and static helpers.
3. **Destructured Block & Loop Parameters**:
   - Multi-target unpacking in block args (`each_pair { |(k, v)| ... }`, `each_with_index { |(item, i)| ... }`).
4. **First-Class Method Variables**:
   - Full `MethodInvoker<T>` / delegate binding for `m = method(:foo)` and `bound = obj.method(:bar)` with `.call`, `.arity`, and `.receiver`.

## QoL & Technical Debt Backlog

### 1. Temporary Hacks & Workarounds to Clean Up Later
* **`stdlib/rack.rb` (`Response#body_text`)**: Uses a raw `<<~VALA` `GLib.StringBuilder` loop instead of `@body.join("")` because `CollectionCallEmitter` currently emits `string.joinv("", list.to_array())`—which breaks on `Gee.ArrayList<string>.to_array()` since Gee arrays are length-counted, not `null`-terminated.
* **`stdlib/rack.rb` (`Response.from_rack`)**: Uses a single-line `<<~VALA` block inspecting `((Gee.Map) obj).value_type == typeof(string)` and `((Gee.List) obj).element_type == typeof(string)` to safely unbox both homogeneous (`Gee.HashMap<string, string>` / `Gee.ArrayList<string>`) and dynamic (`RbValue`) Rack tuples without pointer-aliasing crashes.
* **`stdlib/webrick.rb` (`HTTPServer#mount_rack` / `#mount_proc` / `#start`)**: Uses single-line `<<~VALA` blocks for `Soup.Server.add_handler` and `GLib.InetAddress` until multi-line `<<~VALA` blocks inside methods and `Soup.Server.add_handler` delegate callbacks work natively in pure Ruby.
* **`test/stdlib/test_webrick_rack.rb` (`/inline` route)**: Uses `# @type [String?]` on `p = env["PATH_INFO"]` so pass 1 knows `p` is `String?` before lambda parameter propagation runs.

### 2. Compiler QoL Improvements
1. **`Gee.ArrayList<string>#join(sep)` in `CollectionCallEmitter`**: Emit a `GLib.StringBuilder` loop instead of `string.joinv(sep, list.to_array())` so `.join` works safely on non-null-terminated Gee arrays.
2. **Multi-line `<<~VALA` inside methods (`PrismLoader.vala`)**: Lower multi-line `<<~VALA` heredocs inside method bodies to `Ir.InlineValaStmt` (matching single-line `<<~VALA`) instead of `InterpolatedStringExpr`.
3. **Pass-1 lambda parameter type propagation (`TypeAnalyzer.vala`)**: Propagate delegate parameter types (`env` -> `Hash<String, String>`) into trailing `{ |env| ... }` blocks *before* analyzing the lambda body on Pass 1, eliminating the need for `# @type` hints on variables derived from block parameters.
4. **Heredoc-safe `RbsEmitter` (`RbsEmitter.vala`)**: Ensure `RbsEmitter` emits concrete delegate return types (`?{ (Ruby::Rack::HandlerFunc?) -> Dynamic }`) instead of `-> void` when a parameter is a named `TypeKind.DELEGATE`.
5. **Runtime `RbValue.from_tuple(...)` helper (`RubyRuntime.vala`)**: Move tuple coercion (`[status, headers, body]`) into a clean runtime helper on `RbValue` or `RubyRuntime` so stdlib libraries don't need inline Gee `element_type` / `value_type` inspection.
