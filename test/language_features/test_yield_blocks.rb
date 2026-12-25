# 1. Annotated `# @yield [Integer]` with `yield` and `block_given?`
# @param n [Integer]
# @yield [Integer]
# @return [Integer]
def each_until(n)
  return 0 if !block_given?
  i = 0
  while i < n
    yield(i)
    i += 1
  end
  return n
end

raise "Expected 0 when no block given" if each_until(3) != 0

sum = 0
res_with_block = each_until(3) do |x|
  sum += x
end
raise "Expected sum == 3, got #{sum}" if sum != 3
raise "Expected res_with_block == 3, got #{res_with_block}" if res_with_block != 3

# 2. Annotated `# @yield [String] -> Integer` with return value & rescue on missing block
# @param word [String]
# @yield [String] -> Integer
# @return [Integer]
def transform_word(word)
  return yield(word)
end

score = transform_word("ruby") { |w| w.length * 10 }
raise "Expected score == 40, got #{score}" if score != 40

caught = ""
begin
  transform_word("fail")
rescue => e
  caught = e.message
end
raise "Expected 'no block given (yield)', got '#{caught}'" if !caught.include?("no block given")

# 3. Unannotated implicit `_block` + `yield` inferring param `(int64)` and return (`Array<String>`) via `next`
def unannotated_yield(n)
  z = yield(n)
  return z || ["fallback"]
end

arr_res = unannotated_yield(4) do |v|
  raise "Expected yielded v == 4, got #{v}" if v != 4
  next ["item_#{v}"]
end
raise "Expected arr_res[0] == 'item_4', got '#{arr_res[0]}'" if arr_res[0] != "item_4"

# 4. Unannotated implicit `_block` + `yield` with implicit tail return (no `next`)
def unannotated_tail_yield(a, b)
  total = yield(a, b)
  return total || 0
end

tail_sum = unannotated_tail_yield(10, 25) do |x, y|
  x + y
end
raise "Expected tail_sum == 35, got #{tail_sum}" if tail_sum != 35

# 5. Unannotated `&block` + `block.call(...)` (statement void vs expression value)
def unannotated_void_call(val, &block)
  block.call(val) if block_given?
end

seen_num = 0
unannotated_void_call(42) { |n| seen_num = n }
raise "Expected seen_num == 42, got #{seen_num}" if seen_num != 42

def unannotated_value_call(prefix, &block)
  res = block.call(prefix)
  return res || "default"
end

mapped_str = unannotated_value_call("hi") { |p| "#{p}_there" }
raise "Expected mapped_str == 'hi_there', got '#{mapped_str}'" if mapped_str != "hi_there"

puts "test_yield_blocks OK"
