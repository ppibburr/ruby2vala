# 1. Case / when (with subject and predicate style)
# @param code [Integer]
# @return [String]
def http_status(code)
  case code
  when 200
    return "OK"
  when 404
    return "Not Found"
  else
    return "Other"
  end
end
raise "Expected 200 -> OK" if http_status(200) != "OK"
raise "Expected 404 -> Not Found" if http_status(404) != "Not Found"
raise "Expected 500 -> Other" if http_status(500) != "Other"

# 2. Begin / rescue / ensure / retry
attempts = 0
ensured = false
begin
  attempts += 1
  raise "boom" if attempts < 2
rescue => e
  retry if attempts < 2
ensure
  ensured = true
end
raise "Expected attempts == 2, got #{attempts}" if attempts != 2

raise "Expected ensure block to run" if !ensured

# 3. Ranges (inclusive & exclusive) + `for..in`
inc_sum = 0
for i in 1..4
  inc_sum += i
end
raise "Expected 1..4 sum == 10, got #{inc_sum}" if inc_sum != 10

exc_sum = 0
for j in 1...4
  exc_sum += j
end
raise "Expected 1...4 sum == 6, got #{exc_sum}" if exc_sum != 6

# 4. Splat `*args` and keyword arguments with defaults
# @param base [Integer]
# @param nums [Array<Integer>]
# @param scale [Integer]
# @return [Integer]
def sum_scaled(base, *nums, scale: 1)
  total = base
  i = 0
  while i < nums.length
    total += nums[i]
    i += 1
  end
  return total * scale
end
raise "Expected sum_scaled(1, 2, 3, scale: 10) == 60" if sum_scaled(1, 2, 3, scale: 10) != 60

# 5. Regex matching & string interpolation
text = "Ruby2Vala-2026"
raise "Expected regex match" if !(text =~ /^Ruby2Vala-\d{4}$/)
raise "Expected interpolation" if "val=#{1 + 2}" != "val=3"

puts "test_parser_constructs OK"
