class Person
  attr_accessor :name
  attr_accessor :age

  # @param name [String]
  # @param age [Integer]
  def initialize(name = "", age = 0)
    @name = name
    @age = age
  end
end

# 1. Dynamic JSON.parse
doc = JSON.parse('{"user":{"name":"Ada","active":true},"tags":["math","code"]}')
raise "Expected user.name == 'Ada'" if doc["user"]["name"].to_s != "Ada"
raise "Expected tags[1] == 'code'" if doc["tags"][1].to_s != "code"

# 2. Typed GObject JSON.parse + .to_json
# @type [Person]
p = JSON.parse('{"name":"Grace","age":85}')
raise "Expected p.name == 'Grace'" if p.name != "Grace"
raise "Expected p.age == 85" if p.age != 85

raw_json = p.to_json
raise "Expected raw_json to contain Grace" if !raw_json.include?("Grace")

# 3. Inline Hash.to_json & Array.to_json
h_json = { "ok" => true, "n" => 3 }.to_json
raise "Expected h_json to contain ok" if !h_json.include?("ok")

a_json = [1, 2, 3].to_json
raise "Expected a_json == '[1,2,3]', got #{a_json}" if a_json != "[1,2,3]"

puts "test_json OK"
