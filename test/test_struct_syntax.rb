# 1. Symbol-only Struct.new
Pair = Struct.new(:x, :y)
p1 = Pair.new(10, 20)
raise "Pair positional failed" unless p1.x == 10 && p1.y == 20

# @type [Pair]
p2 = [30, 40]
# @type [Pair]
p3 = { x: 50, y: 60 }
raise "Pair literal failed" unless p3.y == 60 && p2.x == 30

# 2. Keyword-default Struct.new
Config = Struct.new(host: "localhost", port: 8080)
c1 = Config.new
c2 = Config.new(port: 9090)
# @type [Config]
c3 = ["example.com", port: 443] # fails -> host = ..., port = port: val
raise "Config failed: infered definition value types, bare .new()" unless c1.host == "localhost" # <-- fails. .new() hits .empty(), but default constructor has defaults, .new() <- no args, shoulda landed there. just need to avoid calling default with not enough parameters, Aaa a = Aaa() {set: in_here} // called constructor needs to have *optional* defaults (and we handle **kwargs as do in methods with **kwargs), or, no args, and wait, actually, why did it land on .empty() ?
raise "Config failed: ^ **kwargs .new()" unless c2.port == 9090 
raise "Config failed, array with **kwargs initializer" unless c3.host == "example.com" && c3.port == 443

# 3. Class-header struct syntax: `class Point < { ... }`
class Point < { x: Integer, y: Integer }
  def sum
    return @x + @y
  end
end

pt1 = Point.new
pt2 = Point.new(3, 4)
pt3 = Point.new(y: 9)
# @type [Point]
pt4 = [7, y: 8] # fails -> Point pt4 = Point.empty () { y = y: 8, x = 7 };
raise "Point failed" unless pt1.sum == 0 && pt2.sum == 7 && pt3.y == 9 
raise "Point failed array initializer with expanded **kwargs" unless pt4.sum == 15

puts "Struct syntax tests passed!"
