# 1. Basic raise + rescue + ensure


begin
  ensure_ran = false
  caught_msg = ""
  raise "boom_error"
  
rescue => e
  caught_msg = e.message
ensure
  ensure_ran = true
end

raise "Expected caught_msg == 'boom_error', got '#{caught_msg}'" if caught_msg != "boom_error"
raise "Expected ensure block to run" if !ensure_ran

# 2. Retry inside begin/rescue
attempts = 0
result = ""

begin
  attempts += 1
  if attempts < 3
    raise "not_ready"
  end
  result = "succeeded_on_#{attempts}"
rescue => _err
  retry
end

raise "Expected attempts == 3, got #{attempts}" if attempts != 3
raise "Expected result == 'succeeded_on_3', got '#{result}'" if result != "succeeded_on_3"

puts "test_exceptions OK"
