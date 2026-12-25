# 1. Custom class operator overloading (`+`, `-`, `<=>` deriving `<`, `>`, `==`)
class Vec2
  # @return [Integer]
  attr_accessor :x
  # @return [Integer]
  attr_accessor :y

  # @param x [Integer]
  # @param y [Integer]
  def initialize(x, y)
    @x = x
    @y = y
  end

  # @param other [Vec2]
  # @return [Vec2]
  def +(other)
    return Vec2.new(@x + other.x, @y + other.y)
  end

  # @param other [Vec2]
  # @return [Integer]
  def <=>(other)
    mag_a = (@x * @x) + (@y * @y)
    mag_b = (other.x * other.x) + (other.y * other.y)
    return 0 if mag_a == mag_b
    return mag_a < mag_b ? -1 : 1
  end
end

a = Vec2.new(1, 2)
b = Vec2.new(3, 4)
c = a + b
raise "Expected c.x == 4 && c.y == 6" if c.x != 4 || c.y != 6
raise "Expected a < b" if !(a < b)
raise "Expected b > a" if !(b > a)
raise "Expected a == Vec2.new(1, 2)" if !(a == Vec2.new(1, 2))

# 2. Generic class `# @generic [T]`
# @generic [T]
class Box
  # @param val [T]
  def initialize(val)
    # @type [T]
    @_val = val
  end

  # @return [T]
  def get
    return @_val
  end
end

# @type [Box<String>]
str_box = Box.new("hello")
raise "Expected str_box.get == 'hello'" if str_box.get != "hello"

# @type [Box<Integer>]
int_box = Box.new(123)
raise "Expected int_box.get == 123" if int_box.get != 123

puts "test_operators_generics OK"
