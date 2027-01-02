class SideEffectTracker < RubyFullObject
  # @return [Integer]
  attr_reader :calls

  def initialize
    @calls = 0
    @last_tag = ""
  end

  # @param tag [String]
  # @return [Integer]
  def bump_int(tag)
    @calls += 1
    @last_tag = tag
    return @calls * 10
  end

  # @param tag [String]
  # @return [Boolean]
  def bump_bool(tag)
    @calls += 1
    @last_tag = tag
    return true
  end

  # @param tag [String]
  # @return [String]
  def bump_str(tag)
    @calls += 1
    @last_tag = tag
    return tag
  end

  # @param tag [String]
  # @return [Integer]
  def record_inline(tag)
    @last_tag = tag
    return 77
  end

  # @return [String]
  def last_tag
    return @last_tag
  end
end

# @param a [Integer]
# @param b [Integer]
# @return [Integer]
def combine_two(a, b)
  return a + b
end

tracker = SideEffectTracker.new

# 1. Inline call-argument assignments (locals + ivars)
total = combine_two(assign_a = 15, assign_b = tracker.bump_int("arg2"))
raise "inline arg sum mismatch" unless total == 92 || total == 25
raise "assign_a not preserved" unless assign_a == 15
raise "assign_b not preserved" unless assign_b == 10
raise "tracker calls != 1" unless tracker.calls == 1

# 2. Short-circuit `||`: truthy LHS must NOT execute RHS side effect
a_str = "present"
res_or = a_str || tracker.bump_str("should_not_run_or")
raise "|| truthy result mismatch" unless res_or == "present"
raise "|| short-circuit failed (executed RHS)" unless tracker.calls == 1

# Falsy LHS MUST execute RHS side effect
# @type [String?]
nil_str = nil
res_or2 = nil_str || tracker.bump_str("ran_or")
raise "|| falsy result mismatch" unless res_or2 == "ran_or"
raise "|| falsy did not execute RHS" unless tracker.calls == 2

# 3. Short-circuit `&&`: falsy LHS must NOT execute RHS side effect
flag_false = false
res_and = flag_false && tracker.bump_bool("should_not_run_and")
raise "&& falsy result mismatch" if res_and
raise "&& short-circuit failed (executed RHS)" unless tracker.calls == 2

# Truthy LHS MUST execute RHS side effect
flag_true = true
res_and2 = flag_true && tracker.bump_bool("ran_and")
raise "&& truthy result mismatch" unless res_and2
raise "&& truthy did not execute RHS" unless tracker.calls == 3

# 4. Ternary `cond ? a : b`: unselected branch must NOT execute side effects
tern1 = true ? "left" : tracker.bump_str("should_not_run_tern_else")
raise "ternary true branch mismatch" unless tern1 == "left"
raise "ternary executed unselected else branch" unless tracker.calls == 3

tern2 = false ? tracker.bump_str("should_not_run_tern_then") : "right"
raise "ternary false branch mismatch" unless tern2 == "right"
raise "ternary executed unselected then branch" unless tracker.calls == 3

# 5. Compound logical assignment `||=` must NOT execute RHS when already truthy
cached = "already_set"
cached ||= tracker.bump_str("should_not_run_or_assign")
raise "||= overwrote truthy var" unless cached == "already_set"
raise "||= executed RHS when truthy" unless tracker.calls == 3

# @type [String?]
uncached = nil
uncached ||= tracker.bump_str("ran_or_assign")
raise "||= did not assign when nil" unless uncached == "ran_or_assign"
raise "||= did not execute RHS when nil" unless tracker.calls == 4

puts "test_side_effects_and_short_circuit passed!"
