require "set"
require "uri"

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

# @param out [Array<Integer>]
# @return [Array<Integer>]
def append_with_reserved_out_param(out = [])
  out << 7
  return out
end

# 1. Default empty hash & reserved Vala keyword parameter names (`out = []`)
h1 = merge_default_hash("a")
raise "default hash failed" unless h1["a"] == "ok"

# @type [Hash<String, String>]
existing_h = { "x" => "1" }
h2 = merge_default_hash("b", existing_h)
raise "passed hash failed" unless h2["x"] == "1" && h2["b"] == "ok"

out_arr = append_with_reserved_out_param
raise "reserved out default param failed" unless out_arr[0] == 7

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

# 5. `URI.decode_www_form`, `Array#to_h`, and `Hash[pairs]`
pairs = URI.decode_www_form("foo&bar=hello+world&baz=1%2F2")
raise "decode_www_form length failed" unless pairs.length == 3

h_from_to_h = pairs.to_h
raise "pairs.to_h failed" unless h_from_to_h["foo"] == "" && h_from_to_h["bar"] == "hello world" && h_from_to_h["baz"] == "1/2"

h_from_hash_ctor = Hash[URI.decode_www_form("x=10&y")]
raise "Hash[pairs] failed" unless h_from_hash_ctor["x"] == "10" && h_from_hash_ctor["y"] == ""

# 6. Generic `Set[...]` type inference, `|`, `&`, `-`, `include?`, `size`, and `to_a`
s1 = Set[1, 2, 3]
s2 = Set[3, 4]
raise "Set union failed" unless (s1 | s2).size == 4
raise "Set intersection failed" unless (s1 & s2).to_a[0] == 3
raise "Set difference failed" unless (s1 - s2).size == 2

s3 = Set["a", "b"]
raise "Set[String] failed" unless s3.include?("a") && s3.to_a[1] == "b"

puts "test_initializers_and_defaults: ok"
