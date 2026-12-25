# 1. Branch & ternary type unification
# @param flag [Boolean]
# @return [Integer]
def branch_int(flag)
  if flag
    return 10
  else
    return 20
  end
end
raise "Expected branch_int(true) == 10" if branch_int(true) != 10

# Nullable unification (`Integer` + `nil` -> `int64?`)
# @param flag [Boolean]
## @ return [int?] # <-- manual fix for: `null' and `int64' are incompatible
#   5x |         if ((v2 != null)) {
def maybe_int(flag)
  return flag ? 42 : nil # error: Cannot resolve target type from `int' and `unowned null'
  # 17~ |     return ((int?) (flag ? 42 : null));

end
v1 = maybe_int(true)
v2 = maybe_int(false)
raise "Expected v1 == 42" if v1 != 42
raise "Expected v2 == nil" if v2 # works :D
raise "Expected v2 == nil" if v2 != nil

# 2. Mixed-type array & hash literal widening -> RbValue + RbValue equality
mixed_arr = [100, "hello", true]
raise "Expected mixed_arr.length == 3" if mixed_arr.length != 3
raise "Expected mixed_arr[0] == 100" if mixed_arr[0] != 100
raise "Expected mixed_arr[1] == 'hello'" if mixed_arr[1] != "hello"
raise "Expected mixed_arr[2] == true" if mixed_arr[2] != true
raise "Expected mixed_arr[0] != 999" if mixed_arr[0] == 999

mixed_hash = { "num" => 7, "str" => "ok" }
raise "Expected mixed_hash['num'] == 7" if mixed_hash["num"] != 7
raise "Expected mixed_hash['str'] == 'ok'" if mixed_hash["str"] != "ok"

# 3. Empty array/hash propagation from return, ternary, and typed parameter
# @param items [Array<String>]
# @return [Integer]
def count_strings(items)
  return items.length
end
raise "Expected count_strings([]) == 0" if count_strings([]) != 0

# @param cond [Boolean]
# @return [Array<String>]
def empty_or_list(cond)
  return cond ? ["a", "b"] : []
end
raise "Expected empty_or_list(false).length == 0" if empty_or_list(false).length != 0
raise "Expected empty_or_list(true).length == 2" if empty_or_list(true).length != 2

puts "test_type_unification OK"
