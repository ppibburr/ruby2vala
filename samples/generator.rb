g = Generator.new do # too few arguments to new (probably <G?> ?)
  (0..3).each do |i|
    defer i
  end
end

puts g.resume   # => 0
puts g.resume   # => 1
x = 0
for i in g
  puts i        # => 2, then 3
  a = i * 2
  p a * i
  y = i
  x = i
end

p x
