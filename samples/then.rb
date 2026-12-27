
# @delegate
# @return [Array<String>]
def a i; end

# @param d [A?]
def b d
  z = d.call(0)
  return z ? z : [sprintf("%s",'oops')]
end

## works with a # removed next line, we can infer params signature at callsite in method? thought we did already?
## @yield [Integer] -> Array<String>
def bb &block
  #z = 
  block.call(3)
  z = ["default"]
  return z || [sprintf("%s",'oops')]
end

## works with a # removed next line, we can infer params signature at callsite in method? thought we did already?
## @yield [Integer] -> Array<String>
def bbb
  z = yield 5
  #z = ["default"]
  return z || [sprintf("%s",'oops')]
end

def async1(loop)
  defer async2(loop)
end

def async2 loop
  GLib::Idle.add method(:async2).callback

  defer
  
  puts :second
  loop.quit
end

def go loop
  p :go
  await async1(loop)
  p :went
end

q = 1.then {|x| 5 }
x = "foo"

b {
  next []
}

bb {|i|
  p i
  #next []
}


rbv = bbb {|i|
  p i
  next []
}

loop = GLib::MainLoop.new
go(loop)
puts :first
loop.run
# => first
# => second
