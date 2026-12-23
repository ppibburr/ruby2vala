class Widget
  attr_accessor :label

  # @param label [String]
  def initialize(label)
    @label = label
  end
end

# 1. #nil?
# @type [String?]
maybe_str = nil
raise "Expected nil maybe_str.nil? == true" if !maybe_str.nil?
maybe_str = "present"
raise "Expected non-nil maybe_str.nil? == false" if maybe_str.nil?

# 2. #is_a? / #kind_of?
w = Widget.new("btn")
raise "Expected w.is_a?(Widget)" if !w.is_a?(Widget)
raise "Expected w.kind_of?(Object)" if !w.kind_of?(Object)
raise "Expected !w.is_a?(String)" if w.is_a?(String)
raise "Expected 42.is_a?(Integer)" if !42.is_a?(Integer)
raise "Expected 'hi'.is_a?(String)" if !"hi".is_a?(String)

# 3. #inspect
raise "Expected 123.inspect == '123'" if 123.inspect != "123"
raise "Expected 'abc'.inspect == '\"abc\"', got #{'abc'.inspect}" if "abc".inspect != "\"abc\""

# 4. #tap
tapped = Widget.new("init").tap do |obj|
  obj.label = "updated"
end
raise "Expected tapped.label == 'updated', got #{tapped.label}" if tapped.label != "updated"

# 5. #then / #yield_self
doubled_len = "hello".then do |s|
  s.length * 2
end
raise "Expected doubled_len == 10, got #{doubled_len}" if doubled_len != 10

puts "test_object_methods OK"
