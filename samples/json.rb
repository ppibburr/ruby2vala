class User < GLib::Object
  # @type [String]
  attr_accessor :name
  
  # we need to detect when to handle this
  # @type [Array<Integer>]
  attr_accessor :scores
  
  # error: `User.get': no suitable method found to override
  # @new
  def [] k
    case k
    when "name"
      return @name
    when "scores"
      return @scores
    else
      return nil
    end
  end
end

# 1. Dynamic JSON traversal (zero schema required)
# this works! and is most important
data = JSON.parse('{"user": {"name": "Alice", "scores": [10, 20]}}')
puts data["user"]["name"]       # => Alice
puts data["user"]["scores"][1]  # => 20

# 2. Schema-typed GObject deserialization
# Would work if not a collection for scores :(
# @type [User]
user = JSON.parse(data["user"].to_json)
puts user["name"] # => Alice
puts user["scores"][1]  # => 20
puts user.name
puts user.scores[1]
# 3. Typed array of GObjects
## .to_json was called on User User#to_json which, is fine if existed ... but, we could perform Json.gobject_to_data ?
# @type [Array<User>]
users = JSON.parse("[#{user.to_json}]")
puts users[0]['name'] # => Alice
puts users[0]['scores'][1]  # => 20
# @type [Array<User>]
users = JSON.parse("[#{Json.gobject_to_data(user)}]")
puts users[0]['name'] # => Alice
puts users[0]['scores'][1]  # => 20
# @type [Array<User>]
users = JSON.parse("[#{data["user"].to_json}]")

puts users[0].name # => Alice
puts users[0].scores[1]  # => 20
