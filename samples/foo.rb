class Foo
  # protected resolved? _bar;
  # public resolved? bar {get {return this._bar}}
  attr_reader :bar#, ...
  
  # protected resolved? _bar;
  # public resolved? bar {set {this._bar = value;}}
  attr_writer :quux#, ...
  
  # public resolved? bar {get;set;}
  attr_accessor :moof#, ...
  
  def initialize
   # protected resolved? other_var;
   @other_var = 5
   @bar = 7
  end
  
  def nice_quux
    return @quux
  end
  
  def nice_quux2
    @quux
  end
  
  def nice_quux3
    return @quux
  end  
end

foo = Foo.new

foo.moof = true  
foo.quux = "abc" 

p foo.bar         == 7
p foo.moof        == true
p foo.nice_quux() == "abc"

ary = ["same", "foo"]

## Suppose we infer to promote to RbValue, well we half did ..
## did compile with the explicit @type tag
# @#type [Array<Dynamic>]
ary1 = []
ary1 << "mixed"
ary1 << 5

ary2 = ["mixed", 6]

puts("%s - %d" % ["a", 1]) # <--
puts("%s - %s" % ary)
puts("%s - %d" % ary1)
puts("%s - %d" % ary2)

x = sprintf("%s - %d", "b", 2)

puts x
puts sprintf("%s - %d", "a", 1)
