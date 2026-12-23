class Animal
  # @return [String]
  def speak
    return "..."
  end
end

class Dog < Animal
  # @return [String]
  def speak
    return "woof"
  end

  # @return [String]
  def fetch
    return "ball"
  end
end

class Cat < Animal
  # @return [String]
  def speak
    return "meow"
  end
end

# 1. Primitive scalar casts via `>>`
f = 42.9
i = Int64 >> f
raise "Expected Int64 >> 42.9 == 42, got #{i}" if i != 42

c  = CInt >> 65
ch = c.chr
raise "Expected CInt >> 65 chr == 'A', got #{ch}" if ch != "A"

# 2. Safe GObject/class downcast via `.as?`
# @type [Animal]
pet = Dog.new
as_dog = Dog.as?(pet)
raise "Expected Dog.as?(pet) to succeed" if as_dog == nil
raise "Expected as_dog.fetch == 'ball'" if as_dog.fetch != "ball"

as_cat = Cat.as?(pet)
raise "Expected Cat.as?(pet) to be nil" if as_cat != nil

puts "test_cast OK"
