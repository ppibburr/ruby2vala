package "gtk+-3.0"

# 1. Custom [] / []= on any Ruby or GObject class
class Box
  def initialize
    # <string, int64> needs int64? generic types need boxed for primitives 
    # @items = {foo: 1, bar: 2}
    
    @items = [:was_bar]
  end

  def [](k)
    return @items[k]
  end

  # @param v [String]
  def []=(k, v)
    @items[k] = v
  end
end

class Box2
  def initialize
    ## error: Assignment: Cannot convert from `Gee.HashMap<string,string>' to `Gee.HashMap<string,RubyRuntime.RbValue>' is now fixed
    @items = {foo: 'bar'}
    
    ## so we need to do the fix for this
    ## @type [Gee.HashMap<string,string>] 
    # @items = {foo: 'bar'}
  end

  def [](k)
    return @items[k]
  end

  # @param v [String]
  def []=(k, v)
    @items[k] = v
  end
end

box = Box.new

# oh yea, can we do this when empty? :D on nullable types T? or RbValue at least, and set null for > old_length < index 
# and, this wasn't even emitted...
box[0] = "foo"

puts box[0]

box2 = Box2.new
puts "one"
box2[:foo] = 'moof'
puts box2[:foo] # works now, but will segfault (return type is void :() when is Gee.HashMap<string, string>

# 2. Vala Structs (e.g. Gdk::RGBA)
# @type [Gdk.RGBA]
color = {red: 1.0, green: 0.5, blue: 0.0, alpha: 1.0}
# @type [Gdk.RGBA]
color2 = [1.0, 0.5, 0.0, 1.0]

puts color[:red]     # -> color.red , working
color[1] = 0.75      # -> color.green = 0.75;
p color[1] # working
