project('ruby2vala', ['vala', 'c'],
  version: '0.1.0',
  default_options: ['warning_level=1']
)

cc = meson.get_compiler('c')

# Core GLib & Libgee dependencies
glib_dep = dependency('glib-2.0')
gobject_dep = dependency('gobject-2.0')
gee_dep = dependency('gee-0.8')
posix_dep = meson.get_compiler('vala').find_library('posix')
libvala_dep = dependency('libvala-0.56')
gio_dep = dependency('gio-2.0')
json_glib_dep = dependency('json-glib-1.0')


# Locate libprism (checks pkg-config first, falls back to standard /usr/local paths)
prism_dep = dependency('prism', required: false)
if not prism_dep.found()
  prism_dep = declare_dependency(
    dependencies: cc.find_library('prism', dirs: ['/usr/local/lib', '/usr/lib']),
    include_directories: include_directories('/usr/local/include')
  )
endif

vapi_dir = meson.current_source_dir() / 'vapi'
bridge_inc = include_directories('src/bridge')

sources = files(
  'src/main.vala',
  'src/bridge/prism_bridge.c',
  'src/ast/RbType.vala',
  'src/ast/IrNodes.vala',
  'src/parser/YardParser.vala',
  'src/parser/PrismLoader.vala',
  'src/parser/node_lower.vala',
  'src/sema/SymbolTable.vala',
  'src/sema/TypeAnalyzer.vala',
  'src/sema/call_inferer.vala',
  'src/runtime/RubyRuntime.vala',
  'src/runtime/RbValue.vala',
  'src/runtime/JsonObject.vala',
  'src/runtime/OptionParser.vala',
  'src/codegen/ValaEmitter.vala',
  'src/codegen/RbsEmitter.vala',
  'src/sema/RbsLoader.vala',
  'src/parser/ProjectLoader.vala',
  'src/sema/VapiLoader.vala',
  'src/codegen/core_call_emitters/collections.vala',
  'src/codegen/core_call_emitters/core_calls.vala',
  'src/codegen/core_call_emitters/exception_call_emitter.vala',
  'src/codegen/core_call_emitters/hash_operations.vala',
  'src/codegen/core_call_emitters/json.vala',
  'src/codegen/core_call_emitters/loops.vala',
  'src/codegen/core_call_emitters/process.vala',
  'src/codegen/core_call_emitters/properties.vala',
  'src/codegen/core_call_emitters/strings.vala',
  'src/sema/core_inferers/class.vala',
  'src/sema/core_inferers/collections.vala',
  'src/sema/core_inferers/core_calls.vala',
  'src/sema/core_inferers/exceptions.vala',
  'src/sema/core_inferers/hash.vala',
  'src/sema/core_inferers/lambda.vala',
  'src/sema/core_inferers/loops.vala',
  'src/sema/core_inferers/process.vala',
  'src/sema/core_inferers/properties.vala',
  'src/sema/core_inferers/string.vala',
  'src/parser/core_lowerers/exception_lowerer.vala',
  'src/parser/core_lowerers/range_for.vala',
  'src/parser/core_lowerers/regex_globals.vala',
  'src/language_features/async.vala',
  'src/language_features/cast.vala',
  'src/language_features/exception_feature.vala',
  'src/language_features/file_test.vala',
  'src/language_features/language_feature.vala',
  'src/language_features/method.vala',
  'src/language_features/object_methods.vala',
  'src/language_features/shell.vala',
  'stdlib/ansi.vala'
)

executable('ruby2vala',
  sources,
  dependencies: [glib_dep, gobject_dep, gee_dep, prism_dep, posix_dep, libvala_dep, gio_dep, json_glib_dep],
  include_directories: bridge_inc,
  vala_args: [
    '--vapidir=' + vapi_dir,
    '--pkg=prism',
    '--pkg=gio-2.0'
  ],
  c_args: [
    '-I' + meson.current_source_dir() / 'src/bridge'
  ],
  install: true
)

install_data(
  'src/runtime/RbValue.vala',
  'src/runtime/RubyRuntime.vala',
  'src/runtime/JsonObject.vala',
  'src/runtime/OptionParser.vala',
  install_dir: get_option('datadir') / 'ruby2vala'
)

