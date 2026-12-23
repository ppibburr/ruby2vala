class Box
  attr_reader :id
  attr_writer :secret
  attr_accessor :title

  # @param id [Integer]
  # @param title [String]
  def initialize(id, title)
    @id = id
    @title = title
    @secret = ""
  end

  # @return [String]
  def summary
    return "#{id}:#{title}:#{@secret}"
  end
end

b = Box.new(7, "draft")
raise "Expected b.id == 7" if b.id != 7
raise "Expected b.title == 'draft'" if b.title != "draft"

b.title = "final"
b.secret = "xyz"
raise "Expected b.summary == '7:final:xyz', got #{b.summary}" if b.summary != "7:final:xyz"

# Property setter inside a closure
["one", "two"].each do |item|
  b.title = item
end
raise "Expected b.title == 'two' after closure setter, got #{b.title}" if b.title != "two"

puts "test_properties OK"
