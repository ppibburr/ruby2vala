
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

# at this point, rbv is RbValue, and, probaly should be Array<RbValue> ? 
