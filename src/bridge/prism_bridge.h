#pragma once
#include <prism.h>
#include <glib.h>

typedef struct {
    char* text;
    size_t start_offset;
    size_t end_offset;
} RbPrismComment;

// Parser lifecycle wrappers (matches libprism v1.3.0 API)
pm_parser_t* rb_prism_parser_new(const uint8_t* source, size_t length);
void rb_prism_parser_free(pm_parser_t* parser);
pm_node_t* rb_prism_parser_parse(pm_parser_t* parser);
pm_node_t* rb_prism_node_list_get(pm_node_list_t* list, size_t index);


// Lifecycle & Comment extraction
GPtrArray* rb_prism_collect_comments(pm_parser_t* parser, const uint8_t* source_start);
void rb_prism_comment_free(gpointer data);

// String & Constant helpers
char* rb_prism_slice(pm_location_t loc);
char* rb_prism_constant_name(pm_parser_t* parser, pm_constant_id_t id);

// Node field extractors (add more as you support more Ruby constructs)
pm_node_list_t* rb_prism_program_statements(pm_node_t* node);
pm_node_list_t* rb_prism_statements_body(pm_node_t* node);

char* rb_prism_class_name(pm_parser_t* parser, pm_node_t* node);
char* rb_prism_class_superclass(pm_parser_t* parser, pm_node_t* node);
pm_node_t* rb_prism_class_body(pm_node_t* node);

char* rb_prism_def_name(pm_parser_t* parser, pm_node_t* node);
pm_node_t* rb_prism_def_receiver(pm_node_t* node);
pm_node_t* rb_prism_def_params(pm_node_t* node);
pm_node_t* rb_prism_def_body(pm_node_t* node);

pm_node_list_t* rb_prism_params_requireds(pm_node_t* params_node);
char* rb_prism_required_param_name(pm_parser_t* parser, pm_node_t* param_node);

char* rb_prism_call_name(pm_parser_t* parser, pm_node_t* node);
pm_node_t* rb_prism_call_receiver(pm_node_t* node);
pm_node_list_t* rb_prism_call_arguments(pm_node_t* node);
pm_node_t* rb_prism_call_block(pm_node_t* node);

char* rb_prism_local_write_name(pm_parser_t* parser, pm_node_t* node);
pm_node_t* rb_prism_local_write_value(pm_node_t* node);

// Variable reads & @ivar / @@cvar writes
char* rb_prism_var_read_name(pm_parser_t* parser, pm_node_t* node);
char* rb_prism_ivar_write_name(pm_parser_t* parser, pm_node_t* node);
pm_node_t* rb_prism_ivar_write_value(pm_node_t* node);
char* rb_prism_cvar_write_name(pm_parser_t* parser, pm_node_t* node);
pm_node_t* rb_prism_cvar_write_value(pm_node_t* node);

// Collections (Array & Hash)
pm_node_list_t* rb_prism_array_elements(pm_node_t* node);
pm_node_list_t* rb_prism_hash_elements(pm_node_t* node);
pm_node_t* rb_prism_assoc_key(pm_node_t* assoc_node);
pm_node_t* rb_prism_assoc_value(pm_node_t* assoc_node);

// Conditionals (If / Elsif / Else)
pm_node_t* rb_prism_if_predicate(pm_node_t* node);
pm_node_t* rb_prism_if_statements(pm_node_t* node);
pm_node_t* rb_prism_if_subsequent(pm_node_t* node);
pm_node_t* rb_prism_else_statements(pm_node_t* node);

// Blocks ({ |x| ... })
pm_node_list_t* rb_prism_block_params(pm_node_t* block_node);
pm_node_t* rb_prism_block_body(pm_node_t* block_node);


pm_node_list_t* rb_prism_super_arguments(pm_node_t* node);
pm_node_t* rb_prism_super_block(pm_node_t* node);

// Operator writes (+=, -=, *=, /=)
char* rb_prism_op_write_name(pm_parser_t* parser, pm_node_t* node);
char* rb_prism_op_write_operator(pm_parser_t* parser, pm_node_t* node);
pm_node_t* rb_prism_op_write_value(pm_node_t* node);

// Explicit return & ||= memoization
pm_node_list_t* rb_prism_return_arguments(pm_node_t* node);
char* rb_prism_or_write_name(pm_parser_t* parser, pm_node_t* node);
pm_node_t* rb_prism_or_write_value(pm_node_t* node);

pm_node_t* rb_prism_unless_predicate(pm_node_t* node);
pm_node_t* rb_prism_unless_statements(pm_node_t* node);
pm_node_t* rb_prism_unless_else(pm_node_t* node);

// String interpolation
pm_node_list_t* rb_prism_interpolated_string_parts(pm_node_t* node);
pm_node_t* rb_prism_embedded_statements(pm_node_t* node);

// Heredoc / Unescaped string helpers (for <<~VALA inline blocks)
gboolean rb_prism_string_is_heredoc(pm_node_t* node);
char* rb_prism_string_unescaped(pm_node_t* node);

// While / Until loops
pm_node_t* rb_prism_while_predicate(pm_node_t* node);
pm_node_t* rb_prism_while_statements(pm_node_t* node);

// Case / When
pm_node_t* rb_prism_case_predicate(pm_node_t* node);
pm_node_list_t* rb_prism_case_conditions(pm_node_t* node);
pm_node_t* rb_prism_case_else(pm_node_t* node);
pm_node_list_t* rb_prism_when_conditions(pm_node_t* node);
pm_node_t* rb_prism_when_statements(pm_node_t* node);

pm_node_t* rb_prism_constant_path_parent(pm_node_t* node);
char* rb_prism_constant_path_name(pm_parser_t* parser, pm_node_t* node);

// Lambdas: ->(x) { ... }
pm_node_list_t* rb_prism_lambda_params(pm_node_t* node);
pm_node_t* rb_prism_lambda_body(pm_node_t* node);

// &block parameter on def
char* rb_prism_params_block_name(pm_parser_t* parser, pm_node_t* params_node);

// yield(args...)
pm_node_list_t* rb_prism_yield_arguments(pm_node_t* node);
char* rb_prism_symbol_name(pm_parser_t* parser, pm_node_t* node);

// Range: start..end or start...end
pm_node_t* rb_prism_range_left(pm_node_t* node);
pm_node_t* rb_prism_range_right(pm_node_t* node);
bool rb_prism_range_exclude_end(pm_node_t* node);

// For loop: for item in collection ... end
char* rb_prism_for_var_name(pm_parser_t* parser, pm_node_t* node);
pm_node_t* rb_prism_for_collection(pm_node_t* node);
pm_node_t* rb_prism_for_statements(pm_node_t* node);

// Regex: /pattern/flags
char* rb_prism_regex_pattern(pm_parser_t* parser, pm_node_t* node);
uint32_t rb_prism_regex_flags(pm_node_t* node);

// Globals & Regex back-references: $$, $1..$9, $&, $~
char* rb_prism_global_var_name(pm_parser_t* parser, pm_node_t* node);
uint32_t rb_prism_numbered_ref_number(pm_node_t* node);
char* rb_prism_back_ref_name(pm_parser_t* parser, pm_node_t* node);

char* rb_prism_constant_name_from_node(pm_parser_t* parser, pm_node_t* node);

pm_node_list_t* rb_prism_interp_regex_parts(pm_node_t* node);

pm_node_t* rb_prism_parentheses_body(pm_node_t* node);

// support exceptions
pm_node_t* rb_prism_begin_statements(pm_node_t* node);
pm_node_t* rb_prism_begin_rescue_clause(pm_node_t* node);
pm_node_t* rb_prism_begin_ensure_clause(pm_node_t* node);

pm_node_list_t* rb_prism_rescue_exceptions(pm_node_t* node);
pm_node_t* rb_prism_rescue_reference(pm_node_t* node);
pm_node_t* rb_prism_rescue_statements(pm_node_t* node);
pm_node_t* rb_prism_rescue_subsequent(pm_node_t* node);
pm_node_t* rb_prism_ensure_statements(pm_node_t* node);

pm_node_t* rb_prism_rescue_mod_expr(pm_node_t* node);
pm_node_t* rb_prism_rescue_mod_fallback(pm_node_t* node);

pm_node_t* rb_prism_and_left(pm_node_t* node);
pm_node_t* rb_prism_and_right(pm_node_t* node);
pm_node_t* rb_prism_or_left(pm_node_t* node);
pm_node_t* rb_prism_or_right(pm_node_t* node);
pm_node_list_t* rb_prism_params_optionals(pm_node_t* node);
char* rb_prism_opt_param_name(pm_parser_t* parser, pm_node_t* node);
pm_node_t* rb_prism_opt_param_value(pm_node_t* node);

pm_node_t* rb_prism_params_rest(pm_node_t* node);
char* rb_prism_rest_param_name(pm_parser_t* parser, pm_node_t* node);
pm_node_t* rb_prism_splat_expression(pm_node_t* node);

char* rb_prism_block_rest_param(pm_parser_t* parser, pm_node_t* blk_node);


pm_node_list_t* rb_prism_params_keywords(pm_node_t* node);
char* rb_prism_keyword_param_name(pm_parser_t* parser, pm_node_t* node);
pm_node_t* rb_prism_keyword_param_value(pm_node_t* node);
pm_node_t* rb_prism_params_keyword_rest(pm_node_t* node);
char* rb_prism_keyword_rest_param_name(pm_parser_t* parser, pm_node_t* node);
pm_node_list_t* rb_prism_keyword_hash_elements(pm_node_t* node);
pm_node_t* rb_prism_assoc_splat_value(pm_node_t* node);

char* rb_prism_node_source(pm_parser_t* parser, pm_node_t* node);
char* rb_prism_symbol_value(pm_parser_t* parser, pm_node_t* node);
char* rb_prism_string_value(pm_parser_t* parser, pm_node_t* node);


pm_node_t* rb_prism_block_arg_expression(pm_node_t* node);
char* rb_prism_module_name(pm_parser_t* parser, pm_node_t* node);
pm_node_t* rb_prism_module_body(pm_node_t* node);


pm_node_list_t* rb_prism_x_string_parts(pm_node_t* node);

pm_node_list_t* rb_prism_next_arguments(pm_node_t* node);
pm_node_list_t* rb_prism_break_arguments(pm_node_t* node);


gboolean rb_prism_has_errors(pm_parser_t* parser);
GPtrArray* rb_prism_collect_errors(pm_parser_t* parser, const uint8_t* source_start);

char* rb_prism_const_write_name(pm_parser_t* parser, pm_node_t* node);

pm_node_t* rb_prism_const_write_value(pm_node_t* node);

pm_node_t* rb_prism_singleton_class_expression(pm_node_t* node);

pm_node_t* rb_prism_singleton_class_body(pm_node_t* node);
