# Ruby2Vala (`ruby2vala`)

**Write idiomatic Ruby. Compile to native C/GObject binaries, shared libraries, and `.gir`/`.typelib` bindings via Vala.**

`ruby2vala` is a self-hosted ahead-of-time Ruby-to-Vala transpiler powered by the official Ruby `Prism` parser, a multi-pass static type inference & unification engine, YARD & `.rbs` type overlays, and direct GObject Introspection (`.vapi` / `.gir` / `.typelib`) interoperability.

---

## Part 1: Overview, Quick Start & Architecture

### Key Highlights
- **Self-Hosted Compiler**: The CLI driver (`src/main.rb`), YARD metadata parser (`src/parser/YardParser.rb`), project loader (`src/parser/ProjectLoader.rb`), and semantic call inferers (`src/sema/core_inferers/*.rb`) are written in Ruby and bootstrapped by `ruby2vala` itself.
- **Zero-Overhead Native Types**: Infers static `int64`, `double`, `bool`, `string`, `Gee.ArrayList<T>`, `Gee.HashMap<K, V>`, value-type `struct`s, `enum`s, and GObject classes, falling back to boxed `RubyRuntime.RbValue` only when heterogeneous types meet.
- **Direct GObject & C Library Interop**: Introspects `.vapi` packages (`gtk+-3.0`, `gio-2.0`, `libsoup-3.0`, `json-glib-1.0`, `posix`, etc.) at compile time—with automatic `(string, len)` overload bridging, trailing-block callback parameter reordering, and GObject signal `.connect` inference.
- **Native Shared Libraries & Bindings**: Compiles Ruby libraries (`ruby2vala lib`) straight into `lib<name>.so`, `<name>.vapi`, `<name>.rbs`, `<name>.deps`, and `<Namespace>-0.1.typelib` for consumption from Vala, C, Python (PyGObject), or GJS.
- **Source-Mapped Compiler Diagnostics**: `CompileError` formats transpiler and `valac` errors with ANSI styling, remapping `rb2v_*.vala` line numbers back to the originating `// @src-line N "file.rb"` comment and printing the offending Ruby source line.

### Prerequisites
- `valac` (`>= 0.56`), `meson`, `ninja`, `g-ir-compiler` (`gobject-introspection`)
- GLib / GIO / Gee / Soup (`glib-2.0`, `gio-2.0`, `gee-0.8`, `json-glib-1.0`, `libsoup-3.0`)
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

# List all supported YARD annotation tags
./build/ruby2vala --tags
```

### Architecture Overview
```text
Ruby Source (.rb) + YARD (# @param, # @yield, # @type) + .rbs Overlays
        │
        ▼
┌───────────────────────────────┐
│  1. Parser (Prism + C Bridge) │  src/parser/PrismLoader.vala, YardParser.rb, ProjectLoader.rb
└───────────────┬───────────────┘
                ▼
┌───────────────────────────────┐
│  2. Semantic Analyzer         │  src/sema/TypeAnalyzer.vala, VapiLoader.vala, RbsLoader.vala
│     - Pass 1: VAPI & Classes  │  src/sema/core_inferers/* (string, hash, collections, loops)
│     - Pass 1.2: Inherited Ctor│  src/language_features/* (method, regex, async, exceptions)
│     - Pass 2/2.5: Unification │
└───────────────┬───────────────┘
                ▼
┌───────────────────────────────┐
│  3. Codegen (Vala + RBS)      │  src/codegen/ValaEmitter.vala, RbsEmitter.vala
└───────────────┬───────────────┘
                ▼
   valac + g-ir-compiler ──▶ Native Binary / lib*.so + .vapi + .rbs + .typelib
```
---

## Part 2: Supported Language Features, Annotations & Standard Library

### Language Features
- **Classes, Modules, Constructors & Inheritance**:
  - Open-class reopening, modules & mixins lowered to Vala interfaces with `# @pre-req` topological deduplication, automatic `virtual`/`override`/`new` modifiers, and `super` forwarding.
  - Default `def initialize`, named Vala constructors (`def self.new_from_url` -> `ClassName.from_url`), automatic inherited superclass constructor synthesis, and GObject `construct {}` / `self.construct {}` / `ClassName.construct {}` blocks with automatic `GLib.Object` promotion.
  - `attr_reader` / `attr_writer` / `attr_accessor`, class variables (`@@cvar`), and file-level or per-declaration `# @namespace`.
- **Declarative Class-Header Sugar**:
  - **Generic classes**: `class Box < [T]` (and `# @generic [T]`)
  - **Enums**: `class Status < [:ok, err: 500]` (and `# @enum`)
  - **Value-type structs**: `class Point < { x: Float, y: Float }` with positional/keyword construction (`Point.new(1.0, 2.0)` / `Point.new(x: 1.0, y: 2.0)`), hash-literal coercion (`pt = {x: 1.0, y: 2.0}`), symbol/string/index access (`pt[:x]`, `pt[0]`), and optional `do ... end` block methods (`# @struct`).
- **Generics, Coroutines & Enumerators**:
  - Generic classes/methods, `method(:fn).generic_call(Type, arg)`, and custom operators (`+`, `-`, `*`, `/`, `%`, `<=>` deriving `<`, `<=`, `>`, `>=`, `==`, `!=`).
  - Lazy coroutine `Generator`s (`Generator.new { defer(val) }`), blockless `.each` returning `RubyRuntime.Enumerator<T>` (`.with_index`, `.map`, `.select`, `.reduce`, `.to_a`, `for..in`), and async/await (`# @async` + `defer` / `await`).
- **Blocks, `yield`, First-Class `Method`s & Keyword Splats**:
  - Signature-cached `R2VBlock_<Sig>` delegates from `# @yield [Args...] -> Ret` **or** automatic parameter & return type inference from `yield` and `block.call(...)` call sites.
  - `method(:fn)`, `Method(:fn)`, bound `obj.method(:m)`, GObject signal `.connect { |sender, ...| ... }`, and keyword / `**kwargs` splat expansion in `puts` / `p` and method calls.
- **Strings, Control Flow, Exceptions & JSON**:
  - In-place `String#<<` (`str << "more"`, `str << 65` codepoint append), `%` formatting, `*` repetition, and slicing (`str[i]`, `str[i, len]`, `str[a..b]`).
  - `if`/`elsif`/`else`, `unless`, short-circuiting `&&` / `||` / ternary `?:`, `case`/`when`, `while`/`until`, `for..in`, inclusive/exclusive ranges, splats (`*args`), `begin`/`rescue`/`ensure`/`retry`, and `# @gobject` / `Json.Serializable` serialization.

### Type Annotations (YARD & `.rbs`)
Run `ruby2vala --tags` for the live compiler tag registry:

| Tag / Syntax | Example | Effect in Vala |
| :--- | :--- | :--- |
| `# @param name [Type]` | `# @param count [Integer]` | Typed parameter (`int64 count`) |
| `# @return [Type]` | `# @return [Array<String>]` | Explicit return type (`Gee.ArrayList<string>`) |
| `# @yield [Args] -> Ret` | `# @yield [String] -> Integer` | Synthesizes `R2VBlock_string_int64` delegate |
| `# @type [Type]` | `# @type [Hash<String, Integer>]` | Explicit local/ivar type (`Gee.HashMap<string, int64?>`) |
| `# @generic [T]` / `< [T]` | `class Box < [T]` | Generic class or method `<T>` |
| `# @enum` / `< [:a, ...]` | `class Color < [:red, :blue]` | Emits Vala `public enum` |
| `# @struct` / `< { ... }` | `class Point < { x: Float }` | Emits Vala `public struct` |
| `# @namespace Name` | `# @namespace Ruby::Rack` | Wraps file or declaration in `namespace Ruby.Rack { ... }` |
| `# @pre-req Type` | `# @pre-req GLib::Object` | Declares Vala interface prerequisite |
| `# @gobject` / `# @signal` | `# @signal clicked` | Derives `GLib.Object` / emits GObject `signal` |
| `# @async` | `# @async` | Emits Vala `async` method supporting `defer` / `await` |
| `# @extern` | `# @extern` | Registers external C/Vala symbol without re-emitting |
| `package "pkg-name"` | `package "libsoup-3.0"` | Introspects `.vapi` and links `--pkg libsoup-3.0` |

### Standard Library (`stdlib/`)
All stdlib modules are written in Ruby, compiled to native shared libraries (`lib*.so`) with generated `.vapi`, `.rbs`, `.deps`, and `.typelib` files, and auto-linked via `require "<name>"`:

| Module | Source | Artifacts | Capabilities |
| :--- | :--- | :--- | :--- |
| **`File`** | `stdlib/file.rb` | `libfile.so`, `file.vapi`, `file.rbs` | `read`, `write`, `exist?`, `size`, `basename`, `dirname`, `extname`, `join`, `delete` |
| **`Dir`** | `stdlib/dir.rb` | `libdir.so`, `dir.vapi`, `dir.rbs` | `entries`, `foreach`, `pwd`, `chdir`, `mkdir`, `rmdir`, `exist?` |
| **`Time`** | `stdlib/time.rb` | `libtime.so`, `time.vapi`, `time.rbs` | `now`, `at`, `utc`, `to_i`, `to_f`, `+`, `-`, `<=>` comparisons |
| **`StringIO`** | `stdlib/stringio.rb` | `libstringio.so`, `stringio.vapi`, `RubyStringio-0.1.typelib` | `open`, `read`, `write`, `puts`, `gets`, `each_line`, `seek`, `rewind`, `eof?`, `close` |
| **`Base64`** | `stdlib/base64.rb` | `libbase64.so`, `base64.vapi`, `RubyBase64-0.1.typelib` | `encode64`, `decode64`, `strict_encode64`, `strict_decode64`, `urlsafe_encode64`, `urlsafe_decode64` |
| **`CSV`** | `stdlib/csv.rb` | `libcsv.so`, `csv.vapi`, `RubyCsv-0.1.typelib` | RFC 4180 `parse`, `parse_line`, `generate`, `generate_line`, `read`, `foreach`, `CSVWriter` |
| **`Ansi`** | `stdlib/ansi.rb` | `libansi.so`, `ansi.vapi`, `RubyAnsi-0.1.typelib` | `GLib.StringBuilder`-backed `AnsiString` (`<<`, `bold`, `bold!`, `invert`, `invert!`, `cell`, `cell!`, `clear`), `Color`, `Graphics`, `Reset` |
| **`Rack`** | `stdlib/rack.rb` | `librack.so`, `rack.vapi`, `RubyRack-0.1.typelib` | Zero-copy lazy `Request`, 3-tier `Response` (`body`, `send_file`, `stream`), `HeaderMiddleware`, server-agnostic `WebSocketConnection` |
| **`RackApp`** | `stdlib/rack_app.rb` | `librack_app.so`, `rack_app.vapi`, `RubyRackApp-0.1.typelib` | Radix-tree router (`:param`, `*splat`), `namespace`, `mount`, `before`, `error`, `ctx.stream`, `app.ws` |
| **`WEBrick`** | `stdlib/webrick.rb` | `libwebrick.so`, `webrick.vapi`, `RubyWEBrick-0.1.typelib` | `libsoup-3.0` `HTTPServer`, `mount_proc`, `mount_rack`, `mount_ws`, 3-tier streaming, `SO_REUSEPORT` `start_workers` |
| **`OptionParser`** | `src/runtime/OptionParser.rb` | Built into `libruby_runtime.so` | Idiomatic `OptionParser.new { \|o\| o.on(...) }` CLI flag parsing |

---

## Part 3: Remaining Roadmap & Technical Debt Backlog

### 1. Compiler Diagnostics & Source Maps
- **Early Semantic Validation (`TypeAnalyzer.vala`)**: Catch invalid interface `@pre-req` satisfaction (`class E; include C` when `E` does not inherit from `C`'s prerequisite), invalid `super` calls with no ancestor method, and unreachable statements before invoking `valac`.
- **Caret Column Pointers & Multi-Error `valac` Reporting**: Extend `CompileError` to render column caret (`^~~~`) underlines from `valac` spans and format all errors in multi-error builds.
- **Native `#line` Directives**: Optionally emit Vala `#line <ruby_line> "<ruby_file>"` directives alongside `// @src-line` comments for native GDB/LLDB stack traces.

### 2. Additional Standard Library Modules
*   **`stdlib/pathname.rb`**: `Pathname` wrapping `GLib.File` / `File` / `Dir` with `/` path joining, `read`, `write`, `children`, and `relative_path_from`.
*   **`stdlib/set.rb`**: `Set<T>` wrapping `Gee.HashSet<T>` with `add`, `include?`, union (`|`), intersection (`&`), difference (`-`), and blockless `.each => Enumerator<T>`.
*   **`stdlib/uri.rb`**: `URI.parse`, `URI.encode_www_form_component`, and `URI.decode_www_form_component` backed by `GLib.Uri`.

### 3. Language & Runtime Ergonomics
*   **Destructured Block Parameters**: Multi-target unpacking in block arguments (`each_pair { |(k, v)| ... }`, `each_with_index { |(item, i)| ... }`).
*   **Hash Blockless `.each => Enumerator<Gee.Map.Entry<K, V>>`**: Extend blockless `.each` to `Gee.HashMap<K, V>` (`hash.each.with_index`, `hash.each.map`).
*   **Runtime `RbValue.from_tuple(...)` Helper**: Move `[status, headers, body]` tuple unboxing out of `stdlib/rack.rb`'s inline `<<~VALA` block into a reusable `RubyRuntime` helper.

## Current Capabilities & Architecture

* **Self-Hosted Compiler Pipeline**: Core CLI orchestration (`src/main.rb`), YARD metadata extraction (`src/parser/YardParser.rb`), and project/dependency loading (`src/parser/ProjectLoader.rb`) are written in Ruby and compiled natively through `ruby2vala`.
* **Rich Struct Lowering**: Supports symbol-only `Struct.new(:x, :y)`, keyword-default `Struct.new(host: "localhost", port: 8080)`, and class-header struct syntax (`class Point < { x: Integer, y: Integer }`) with positional, keyword, and mixed `[pos, kw: val]` initializers.
* **Source-Mapped Multi-Error Diagnostics**: Maps `valac` and C compiler errors back to exact Ruby file paths and line numbers via `// @src-line` directives, displaying aligned `^~~~` caret pointers and multi-error summaries.
* **Standard Library (`stdlib/`)**:
  * **Core I/O & Filesystem**: `IO`, `File`, `Dir`, `StringIO`, and `Pathname` (`+` / `/` path joining, file/directory predicates, `mkpath`, `children`, `read`, `write`).
  * **Data Structures & Utilities**: `Set<T>` (`add`, `<<`, `delete`, `include?`, `|`, `&`, `-`, `each`), `Time` (with overloaded arithmetic operators), `Base64`, `CSV`, and `URI` (`parse`, `encode_www_form_component`, `decode_www_form_component`).
  * **Networking & Web**: `Socket`, `AServer`, `Rack`, `RackApp`, and `WEBrick`.
  * **Terminal Styling**: `Ansi` (`AnsiString` cell styling and ANSI color utilities).
