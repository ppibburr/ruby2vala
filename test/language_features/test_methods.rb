# 1. Top-level `method(:fn)` & `Method(:fn)` with `.arity` and `.call(...)`
# @param a [Integer]
# @param b [Integer]
# @return [Integer]
def add_nums(a, b)
  return a + b
end

raise "Expected method(:add_nums).arity == 2" if method(:add_nums).arity != 2
raise "Expected method(:add_nums).call(3, 4) == 7" if method(:add_nums).call(3, 4) != 7
raise "Expected Method(:add_nums).call(10, 20) == 30" if Method(:add_nums).call(10, 20) != 30

# 2. Bound instance method `obj.method(:greet)`
class Greeter
  # @param prefix [String]
  def initialize(prefix)
    @prefix = prefix
  end

  # @param target [String]
  # @return [String]
  def greet(target)
    return "#{@prefix}, #{target}!"
  end
end

g = Greeter.new("Hello")
raise "Expected g.method(:greet).arity == 1" if g.method(:greet).arity != 1
raise "Expected g.method(:greet).call('Vala') == 'Hello, Vala!'" if g.method(:greet).call("Vala") != "Hello, Vala!"

# 3. Passing `&method(:handler)` into a delegate-accepting method
# @param x [Integer]
# @return [Integer]
def triple(x)
  return x * 3
end

# @param val [Integer]
# @yield [Integer] -> Integer
# @return [Integer]
def apply_op(val, &block)
  return block.call(val)
end

raise "Expected apply_op(5, &method(:triple)) == 15" if apply_op(5, &method(:triple)) != 15

# 4. Generic method reference `method(:identity).generic_call(Type, val)`
# @generic [T]
# @param x [T]
# @return [T]
def identity(x)
  return x
end

# 5. Super forwarding closures: `method(:super)` & `superclass.instance_method(:name)`
class LoudGreeter < Greeter
  # @param target [String]
  # @return [String]
  def greet(target)
    sup_fn = method(:super)
    base_msg = sup_fn.call(target)
    return base_msg.upcase
  end

  # @param target [String]
  # @return [String]
  def greet_via_superclass(target)
    unbound_sup = superclass.instance_method(:greet)
    return "[#{unbound_sup.call(target)}]"
  end

  # @param val [String]
  def initialize(val)
    super(val)
  end
end


lg = LoudGreeter.new("Hi")
raise "Expected lg.greet('Vala') == 'HI, VALA!'" if lg.greet("Vala") != "HI, VALA!"
raise "Expected lg.greet_via_superclass('Vala') == '[Hi, Vala!]'" if lg.greet_via_superclass("Vala") != "[Hi, Vala!]"


gen_str = method(:identity).generic_call(String, "typed")
raise "Expected gen_str == 'typed'" if gen_str != "typed"

gen_int = method(:identity).generic_call(Integer, 99)
raise "Expected gen_int == 99" if gen_int != 99

puts "test_methods OK"

m_add = method(:add_nums)
raise "Expected m_add.arity == 2" if m_add.arity != 2
raise "Expected m_add.call(3, 4) == 7" if m_add.call(3, 4) != 7

bound_greet = g.method(:greet)
raise "Expected bound_greet.arity == 1" if bound_greet.arity != 1
raise "Expected bound_greet.call('Vala') == 'Hello, Vala!'" if bound_greet.call("Vala") != "Hello, Vala!"
