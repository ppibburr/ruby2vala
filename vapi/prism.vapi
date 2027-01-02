[CCode (cheader_filename = "prism.h,prism_bridge.h")]
namespace Prism {
    [SimpleType]
    [CCode (cname = "pm_location_t")]
    public struct Location {
        public uint8* start;
        public uint8* end;
    }

    [Compact]
    [CCode (cname = "pm_node_t")]
    public class Node {
        public NodeType type;
        public Location location;
    }

    [Compact]
    [CCode (cname = "pm_node_list_t")]
    public class NodeList {
        public size_t size;

        [CCode (cname = "rb_prism_node_list_get")]
        public unowned Node get (size_t index);
    }


    [Compact]
    [CCode (cname = "RbPrismComment")]
    public class CommentItem {
        public string text;
        public size_t start_offset;
        public size_t end_offset;
    }

    [CCode (cname = "pm_node_type_t", cprefix = "PM_", cheader_filename = "prism.h", has_type_id = false)]
    public enum NodeType {
        PROGRAM_NODE,
        STATEMENTS_NODE,
        CLASS_NODE,
        DEF_NODE,
        CALL_NODE,
        INTEGER_NODE,
        FLOAT_NODE,
        STRING_NODE,
        TRUE_NODE,
        FALSE_NODE,
        NIL_NODE,
        ARRAY_NODE,
        HASH_NODE,
        IF_NODE,
        LOCAL_VARIABLE_READ_NODE,
        LOCAL_VARIABLE_WRITE_NODE,
        INSTANCE_VARIABLE_READ_NODE,
        INSTANCE_VARIABLE_WRITE_NODE,
        CLASS_VARIABLE_READ_NODE,
        CLASS_VARIABLE_WRITE_NODE,
        SYMBOL_NODE,
        ASSOC_NODE,
        ELSE_NODE,
        BLOCK_NODE,
        CONSTANT_READ_NODE,
        SELF_NODE,
        SUPER_NODE,
        FORWARDING_SUPER_NODE,
        LOCAL_VARIABLE_OPERATOR_WRITE_NODE,
        INSTANCE_VARIABLE_OPERATOR_WRITE_NODE,
        CLASS_VARIABLE_OPERATOR_WRITE_NODE,
        RETURN_NODE,
        LOCAL_VARIABLE_OR_WRITE_NODE,
        INSTANCE_VARIABLE_OR_WRITE_NODE,
        CLASS_VARIABLE_OR_WRITE_NODE,
        UNLESS_NODE,
        INTERPOLATED_STRING_NODE,
        EMBEDDED_STATEMENTS_NODE,
        WHILE_NODE,
        UNTIL_NODE,
        CASE_NODE,
        WHEN_NODE,
        CONSTANT_PATH_NODE,
        LAMBDA_NODE,
        YIELD_NODE,
        KEYWORD_HASH_NODE,
        RANGE_NODE,
        FOR_NODE,
        REGULAR_EXPRESSION_NODE,
        INTERPOLATED_REGULAR_EXPRESSION_NODE,
        GLOBAL_VARIABLE_READ_NODE,
        NUMBERED_REFERENCE_READ_NODE,
        BACK_REFERENCE_READ_NODE,
        PARENTHESES_NODE,
        BEGIN_NODE,
        RESCUE_NODE,
        ENSURE_NODE,
        RESCUE_MODIFIER_NODE,
        RETRY_NODE,
        AND_NODE,
        OR_NODE,
        REST_PARAMETER_NODE,
        SPLAT_NODE,
      REQUIRED_KEYWORD_PARAMETER_NODE,
      OPTIONAL_KEYWORD_PARAMETER_NODE,
      KEYWORD_REST_PARAMETER_NODE,
      ASSOC_SPLAT_NODE,
      BLOCK_ARGUMENT_NODE,
      MODULE_NODE,
      X_STRING_NODE,
      INTERPOLATED_X_STRING_NODE,
      NEXT_NODE,
      BREAK_NODE,
      CONSTANT_WRITE_NODE,
      ARGUMENTS_NODE,
      MULTI_TARGET_NODE,
      SINGLETON_CLASS_NODE



    }

    [Compact]
    [CCode (cname = "pm_parser_t", free_function = "rb_prism_parser_free")]
    public class Parser {
        [CCode (cname = "rb_prism_parser_new")]
        public Parser ([CCode (array_length_type = "size_t")] uint8[] source);

        [CCode (cname = "rb_prism_parser_parse")]
        public unowned Node parse ();
    }

    // Bindings to your prism_bridge.c helpers
    namespace Bridge {
        [CCode (cname = "rb_prism_collect_comments")]
        public static GLib.GenericArray<CommentItem> collect_comments (Parser parser, uint8* source_start);

        [CCode (cname = "rb_prism_slice")]
        public static string slice (Location loc);

        [CCode (cname = "rb_prism_program_statements")]
        public static unowned NodeList program_statements (Node node);

        [CCode (cname = "rb_prism_statements_body")]
        public static unowned NodeList statements_body (Node node);

        [CCode (cname = "rb_prism_class_name")]
        public static string class_name (Parser parser, Node node);

        [CCode (cname = "rb_prism_class_superclass")]
        public static string? class_superclass (Parser parser, Node node);

        [CCode (cname = "rb_prism_class_body")]
        public static unowned Node? class_body (Node node);

        [CCode (cname = "rb_prism_def_name")]
        public static string def_name (Parser parser, Node node);

        [CCode (cname = "rb_prism_def_receiver")]
        public static unowned Node? def_receiver (Node node);

        [CCode (cname = "rb_prism_def_params")]
        public static unowned Node? def_params (Node node);

        [CCode (cname = "rb_prism_def_body")]
        public static unowned Node? def_body (Node node);

        [CCode (cname = "rb_prism_params_requireds")]
        public static unowned NodeList params_requireds (Node params_node);

        [CCode (cname = "rb_prism_required_param_name")]
        public static string required_param_name (Parser parser, Node param_node);

        [CCode (cname = "rb_prism_call_name")]
        public static string call_name (Parser parser, Node node);

        [CCode (cname = "rb_prism_call_receiver")]
        public static unowned Node? call_receiver (Node node);

        [CCode (cname = "rb_prism_call_arguments")]
        public static unowned NodeList? call_arguments (Node node);

        [CCode (cname = "rb_prism_call_block")]
        public static unowned Node? call_block (Node node);

        [CCode (cname = "rb_prism_local_write_name")]
        public static string local_write_name (Parser parser, Node node);

        [CCode (cname = "rb_prism_local_write_value")]
        public static unowned Node local_write_value (Node node);
        
        [CCode (cname = "rb_prism_var_read_name")]
        public static string var_read_name (Parser parser, Node node);

        [CCode (cname = "rb_prism_ivar_write_name")]
        public static string ivar_write_name (Parser parser, Node node);

        [CCode (cname = "rb_prism_ivar_write_value")]
        public static unowned Node ivar_write_value (Node node);

        [CCode (cname = "rb_prism_cvar_write_name")]
        public static string cvar_write_name (Parser parser, Node node);

        [CCode (cname = "rb_prism_cvar_write_value")]
        public static unowned Node cvar_write_value (Node node);

        [CCode (cname = "rb_prism_array_elements")]
        public static unowned NodeList array_elements (Node node);

        [CCode (cname = "rb_prism_hash_elements")]
        public static unowned NodeList hash_elements (Node node);

        [CCode (cname = "rb_prism_assoc_key")]
        public static unowned Node? assoc_key (Node assoc_node);

        [CCode (cname = "rb_prism_assoc_value")]
        public static unowned Node? assoc_value (Node assoc_node);

        [CCode (cname = "rb_prism_if_predicate")]
        public static unowned Node if_predicate (Node node);

        [CCode (cname = "rb_prism_if_statements")]
        public static unowned Node? if_statements (Node node);

        [CCode (cname = "rb_prism_if_subsequent")]
        public static unowned Node? if_subsequent (Node node);

        [CCode (cname = "rb_prism_else_statements")]
        public static unowned Node? else_statements (Node node);

        [CCode (cname = "rb_prism_block_params")]
        public static unowned NodeList? block_params (Node block_node);

        [CCode (cname = "rb_prism_block_body")]
        public static unowned Node? block_body (Node block_node);
        
        [CCode (cname = "rb_prism_super_arguments")]
        public static unowned NodeList? super_arguments (Node node);

        [CCode (cname = "rb_prism_super_block")]
        public static unowned Node? super_block (Node node);
        
        [CCode (cname = "rb_prism_op_write_name")]
        public static string op_write_name (Parser parser, Node node);

        [CCode (cname = "rb_prism_op_write_operator")]
        public static string op_write_operator (Parser parser, Node node);

        [CCode (cname = "rb_prism_op_write_value")]
        public static unowned Node op_write_value (Node node);
        
        [CCode (cname = "rb_prism_return_arguments")]
        public static unowned NodeList? return_arguments (Node node);

        [CCode (cname = "rb_prism_or_write_name")]
        public static string or_write_name (Parser parser, Node node);

        [CCode (cname = "rb_prism_or_write_value")]
        public static unowned Node or_write_value (Node node);
        
        [CCode (cname = "rb_prism_unless_predicate")]
        public static unowned Node unless_predicate (Node node);

        [CCode (cname = "rb_prism_unless_statements")]
        public static unowned Node? unless_statements (Node node);

        [CCode (cname = "rb_prism_unless_else")]
        public static unowned Node? unless_else (Node node);
        
        [CCode (cname = "rb_prism_interpolated_string_parts")]
        public static unowned NodeList interpolated_string_parts (Node node);

        [CCode (cname = "rb_prism_embedded_statements")]
        public static unowned Node? embedded_statements (Node node);

        [CCode (cname = "rb_prism_string_is_heredoc")]
        public static bool string_is_heredoc (Node node);

        [CCode (cname = "rb_prism_string_unescaped")]
        public static string string_unescaped (Node node);

        [CCode (cname = "rb_prism_while_predicate")]
        public static unowned Node while_predicate (Node node);

        [CCode (cname = "rb_prism_while_statements")]
        public static unowned Node? while_statements (Node node);

        [CCode (cname = "rb_prism_case_predicate")]
        public static unowned Node? case_predicate (Node node);

        [CCode (cname = "rb_prism_case_conditions")]
        public static unowned NodeList case_conditions (Node node);

        [CCode (cname = "rb_prism_case_else")]
        public static unowned Node? case_else (Node node);

        [CCode (cname = "rb_prism_when_conditions")]
        public static unowned NodeList when_conditions (Node node);

        [CCode (cname = "rb_prism_when_statements")]
        public static unowned Node? when_statements (Node node);
        
        [CCode (cname = "rb_prism_constant_path_parent")]
        public static unowned Node? constant_path_parent (Node node);

        [CCode (cname = "rb_prism_constant_path_name")]
        public static string constant_path_name (Parser parser, Node node);

        [CCode (cname = "rb_prism_lambda_params")]
        public static unowned NodeList? lambda_params (Node node);

        [CCode (cname = "rb_prism_lambda_body")]
        public static unowned Node? lambda_body (Node node);

        [CCode (cname = "rb_prism_params_block_name")]
        public static string? params_block_name (Parser parser, Node? params_node);

        [CCode (cname = "rb_prism_yield_arguments")]
        public static unowned NodeList? yield_arguments (Node node);    
    
        [CCode (cname = "rb_prism_symbol_name")]
        public static string symbol_name (Parser parser, Node node);  
        
        [CCode (cname = "rb_prism_range_left")]
        public static unowned Node? range_left (Node node);

        [CCode (cname = "rb_prism_range_right")]
        public static unowned Node? range_right (Node node);

        [CCode (cname = "rb_prism_range_exclude_end")]
        public static bool range_exclude_end (Node node);

        [CCode (cname = "rb_prism_for_var_name")]
        public static string for_var_name (Parser parser, Node node);

        [CCode (cname = "rb_prism_for_collection")]
        public static unowned Node? for_collection (Node node);

        [CCode (cname = "rb_prism_for_statements")]
        public static unowned Node? for_statements (Node node); 
        
        [CCode (cname = "rb_prism_regex_pattern")]
        public static string regex_pattern (Parser parser, Node node);

        [CCode (cname = "rb_prism_regex_flags")]
        public static uint32 regex_flags (Node node);

        [CCode (cname = "rb_prism_global_var_name")]
        public static string global_var_name (Parser parser, Node node);

        [CCode (cname = "rb_prism_numbered_ref_number")]
        public static uint32 numbered_ref_number (Node node);

        [CCode (cname = "rb_prism_back_ref_name")]
        public static string back_ref_name (Parser parser, Node node);
   
        [CCode (cname = "rb_prism_constant_name_from_node")]
        public static string constant_name_from_node (Parser parser, Node node);
        
        [CCode (cname = "rb_prism_interp_regex_parts")]
        public static unowned NodeList interp_regex_parts (Node node);
    
        [CCode (cname = "rb_prism_parentheses_body")]
        public static unowned Node? parentheses_body (Node node);
        
        [CCode (cname = "rb_prism_begin_statements")]
        public static unowned Node? begin_statements (Node node);

        [CCode (cname = "rb_prism_begin_rescue_clause")]
        public static unowned Node? begin_rescue_clause (Node node);

        [CCode (cname = "rb_prism_begin_ensure_clause")]
        public static unowned Node? begin_ensure_clause (Node node);

        [CCode (cname = "rb_prism_rescue_exceptions")]
        public static unowned NodeList rescue_exceptions (Node node);

        [CCode (cname = "rb_prism_rescue_reference")]
        public static unowned Node? rescue_reference (Node node);

        [CCode (cname = "rb_prism_rescue_statements")]
        public static unowned Node? rescue_statements (Node node);

        [CCode (cname = "rb_prism_rescue_subsequent")]
        public static unowned Node? rescue_subsequent (Node node);

        [CCode (cname = "rb_prism_ensure_statements")]
        public static unowned Node? ensure_statements (Node node);

        [CCode (cname = "rb_prism_rescue_mod_expr")]
        public static unowned Node? rescue_mod_expr (Node node);

        [CCode (cname = "rb_prism_rescue_mod_fallback")]
        public static unowned Node? rescue_mod_fallback (Node node);
    
        [CCode (cname = "rb_prism_and_left")]
        public static unowned Node and_left (Node node);

        [CCode (cname = "rb_prism_and_right")]
        public static unowned Node and_right (Node node);

        [CCode (cname = "rb_prism_or_left")]
        public static unowned Node or_left (Node node);

        [CCode (cname = "rb_prism_or_right")]
        public static unowned Node or_right (Node node);
        
        [CCode (cname = "rb_prism_params_optionals")]
        public static unowned NodeList params_optionals (Node node);

        [CCode (cname = "rb_prism_opt_param_name")]
        public static string opt_param_name (Parser parser, Node node);

        [CCode (cname = "rb_prism_opt_param_value")]
        public static unowned Node opt_param_value (Node node);

    
        [CCode (cname = "rb_prism_params_rest")]
        public static unowned Node? params_rest (Node node);

        [CCode (cname = "rb_prism_rest_param_name")]
        public static string rest_param_name (Parser parser, Node node);

        [CCode (cname = "rb_prism_splat_expression")]
        public static unowned Node? splat_expression (Node node);
        [CCode (cname = "rb_prism_block_rest_param")]
        public static string? block_rest_param (Parser parser, Node blk_node);
        
      [CCode (cname = "rb_prism_params_keywords")]
      public static unowned NodeList? params_keywords (Node node);

      [CCode (cname = "rb_prism_keyword_param_name")]
      public static string keyword_param_name (Parser parser, Node node);

      [CCode (cname = "rb_prism_keyword_param_value")]
      public static unowned Node? keyword_param_value (Node node);

      [CCode (cname = "rb_prism_params_keyword_rest")]
      public static unowned Node? params_keyword_rest (Node node);

      [CCode (cname = "rb_prism_keyword_rest_param_name")]
      public static string keyword_rest_param_name (Parser parser, Node node);

      [CCode (cname = "rb_prism_keyword_hash_elements")]
      public static unowned NodeList? keyword_hash_elements (Node node);

      [CCode (cname = "rb_prism_assoc_splat_value")]
      public static unowned Node? assoc_splat_value (Node node);

        
        [CCode (cname = "rb_prism_node_source")]
        public static string node_source (Parser parser, Node node);

        [CCode (cname = "rb_prism_symbol_value")]
        public static string symbol_value (Parser parser, Node node);

        [CCode (cname = "rb_prism_string_value")]
        public static string string_value (Parser parser, Node node);
        
        [CCode (cname = "rb_prism_block_arg_expression")]
        public static unowned Prism.Node? block_arg_expression (Prism.Node node);
        [CCode (cname = "rb_prism_module_name")]
        public static string module_name (Prism.Parser parser, Prism.Node node);

        [CCode (cname = "rb_prism_module_body")]
        public static unowned Prism.Node? module_body (Prism.Node node);

        [CCode (cname = "rb_prism_x_string_parts")]
        public static unowned Prism.NodeList? x_string_parts (Prism.Node node);
        [CCode (cname = "rb_prism_next_arguments")]
        public static unowned Prism.NodeList? next_arguments (Prism.Node node);

        [CCode (cname = "rb_prism_break_arguments")]
        public static unowned Prism.NodeList? break_arguments (Prism.Node node);

        [CCode (cname = "rb_prism_has_errors")]
        public static bool has_errors (Parser parser);

        [CCode (cname = "rb_prism_collect_errors")]
        public static GLib.GenericArray<string> collect_errors (Parser parser, uint8* source_start);
        
        [CCode (cname = "rb_prism_const_write_name")]
        public static string const_write_name (Parser parser, Node node);

        [CCode (cname = "rb_prism_const_write_value")]
        public static unowned Node const_write_value (Node node);
        
        [CCode (cname = "rb_prism_singleton_class_expression")]
        public static unowned Node? singleton_class_expression (Node node);

        [CCode (cname = "rb_prism_singleton_class_body")]
        public static unowned Node? singleton_class_body (Node node);


}
}
