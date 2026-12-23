# 1. ENV write, read, and fetch
ENV["R2V_TEST_KEY"] = "hello_r2v"
val = ENV["R2V_TEST_KEY"]
raise "Expected ENV['R2V_TEST_KEY'] == 'hello_r2v', got #{val}" if val != "hello_r2v"

missing = ENV["R2V_NONEXISTENT_VAR_999"]
raise "Expected missing ENV var to be nil" if missing != nil

fetched = ENV.fetch("R2V_NONEXISTENT_VAR_999", "fallback_val")
raise "Expected ENV.fetch fallback == 'fallback_val', got #{fetched}" if fetched != "fallback_val"

# 2. Backtick and %x{...} shell commands
out1 = `echo r2v_shell_ok`.strip
raise "Expected backtick output 'r2v_shell_ok', got '#{out1}'" if out1 != "r2v_shell_ok"

word = "interpolated"
out2 = %x{echo #{word}}.strip
raise "Expected %x output 'interpolated', got '#{out2}'" if out2 != "interpolated"

puts "test_shell_env OK"
