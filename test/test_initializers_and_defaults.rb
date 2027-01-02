class Item
  # @return [String]
  attr_accessor :label

  # @param label [String]
  def initialize(label)
    @label = label
  end
end

class PairBox
  # @return [Integer]
  attr_accessor :count

  class << PairBox
    # @param *args [Dynamic]
    # @return [PairBox]
    def [](*args)
      return PairBox.new(*args)
    end
  end

  # @param *args [Dynamic]
  def initialize(*args)
    @count = args.length
  end
end

class ExactPair
  # @return [Integer]
  attr_accessor :sum

  class << self
    # @param a [Integer]
    # @param b [Integer]
    # @return [ExactPair]
    def [](a, b)
      return ExactPair.new(a, b)
    end
  end

  # @param a [Integer]
  # @param b [Integer]
  def initialize(a, b)
    @sum = a + b
  end
end

# @param k [String]
# @param h [Hash<String, String>?]
# @return [Hash<String, String>]
def merge_default_hash(k, h = {})
  h[k] = "ok"
  return h
end

# 1. Default empty hash with nullable Hash<K,V>? annotation
h1 = merge_default_hash("a")
raise "default hash failed" unless h1["a"] == "ok"

# @type [Hash<String, String>]
existing_h = { "x" => "1" }
h2 = merge_default_hash("b", existing_h)
raise "passed hash failed" unless h2["x"] == "1" && h2["b"] == "ok"

# 2. Empty `{}` and `[]` propagation through `||`, `||=`, and ternary `?:`
# @type [Hash<String, String>?]
nil_h = nil
# @type [Hash<String, String>]
m_or = nil_h || {}
m_or["k1"] = "v1"
raise "|| {} failed" unless m_or["k1"] == "v1"

# @type [Hash<String, String>?]
m_or_assign = nil
m_or_assign ||= {}
m_or_assign["k2"] = "v2"
raise "||= {} failed" unless m_or_assign["k2"] == "v2"

# @type [Hash<String, String>]
m_tern1 = false ? m_or : {}
m_tern1["k3"] = "v3"
raise "ternary false {} failed" unless m_tern1["k3"] == "v3"

# @type [Hash<String, String>]
m_tern2 = true ? {} : m_or
m_tern2["k4"] = "v4"
raise "ternary true {} failed" unless m_tern2["k4"] == "v4"

# @type [Array<String>?]
nil_arr = nil
# @type [Array<String>]
a_or = nil_arr || []
a_or << "hello"
raise "|| [] failed" unless a_or[0] == "hello"

# 3. `Array[]`, `Hash[]`, `SomeType[]`, and generic `Array[T].new` / `Hash[K, V].new`
dyn_arr = Array[]
dyn_arr << "one"
raise "Array[] failed" unless dyn_arr.length == 1

dyn_hash = Hash[]
dyn_hash["k"] = "v"
raise "Hash[] failed" unless dyn_hash["k"] == "v"

items = Item[]
items << Item.new("first")
raise "Item[] failed" unless items.length == 1 && items[0].label == "first"

typed_arr = Array[String].new
typed_arr << "typed"
raise "Array[String].new failed" unless typed_arr[0] == "typed"

typed_hash = Hash[String, Integer].new
typed_hash["n"] = 42
raise "Hash[String, Integer].new failed" unless typed_hash["n"] == 42

# 4. `class << Bar` and `class << self` with `def [](*args)` and `def [](a, b)`
pb = PairBox[10, 20, 30]
raise "PairBox[*args] failed" unless pb.count == 3

ep = ExactPair[17, 25]
raise "ExactPair[a, b] failed" unless ep.sum == 42

puts "test_initializers_and_defaults: ok"
