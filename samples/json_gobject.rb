package "gee-0.8"
package "json-glib-1.0"

# @gobject
class User
  attr_accessor :name
  # @type [Integer]
  attr_accessor :id
  def initialize
    @id   = User.next_id
    @name = "User #{id}"
  end
  
  def self.next_id
    return 1
  end
end

# @gobject
class Group
  include Json.Serializable

  # @type [String]
  attr_accessor :title
  attr_accessor :members

  def initialize
    @members = [User.new]
  end

  # @param property_name [String]
  # @param value [GLib.Value]
  # @param pspec [GLib.ParamSpec]
  # @return [Json.Node]
  def serialize_property (property_name, value, pspec)
    # we know property types, this could be done by ruby2vala
    if (property_name == "members")
      array = Json::Array.new();
      
      for member in members
        # Serialize each child GObject into a Json.Node
        # need support <<, push, etc
        array.add_element(Json.gobject_serialize(member));
      end
      
      node = Json::Node.new(Json::NodeType::ARRAY);
      node.set_array(array);
      
      return node;
    end
    # Fallback to default behavior for standard properties
    return default_serialize_property(property_name, value, pspec);
  end

  # @param property_name [String]
  # @param out value [GLib.Value]
  # @param pspec [GLib.ParamSpec]
  # @param property_node [Json.Node]
  def deserialize_property(property_name, value, pspec, property_node)
    if (property_name == "members" && property_node.get_node_type() == Json::NodeType::ARRAY)
      # @type [Array<User>]
      list = [];
      
      for element in property_node.get_array().get_elements()
        user = User.as? Json.gobject_deserialize(typeof(User), Json::Node >> element);
        
        if (user != nil)
            list << user
        end
      end
      
      value = list
      
      return true;
    end
    
    return default_deserialize_property(property_name, value, pspec, property_node);
  end
end

  # @param n [Json.Node]
  # @param k [String]
  # @return [Dynamic]
  def self.jsget o,k
    n = o.get_member(k)
    t = n.get_node_type()
    case t
    when <<~VALA
      Json.NodeType.VALUE
    VALA
      case n.get_value_type
      when <<~VALA
        typeof(string)
      VALA
        return n.get_string
      when <<~VALA
        typeof(int64)
      VALA
        return n.get_int
      when <<~VALA
        typeof(bool)
      VALA
        return n.get_boolean
      end
    end
    return nil
  end

module ToJson
  include Json.Serializable

  def to_json
    # @type [size_t]
    length = 0
    return Json.gobject_to_data(self, length)
  end
end

# module JSONObject
#   ## TODO: interface get/set field backing ?
#   # @type [Json.Object]
#   attr_accessor :data
#   def get k
#     return jsget(data,k)
#   end
# end

class JSONObjectImplementor
  # include JSONObject
  
  def initialize buff
    parser = Json::Parser.new();
    parser.load_from_data(buff, -1)
    root = parser.get_root().get_object();
    @data = root
  end
  
  ## TODO: [], k => get(k)
  #def [] k
  #  get(k)
  #end
end

class Test
  include Json::Serializable
  # We know ToJson prereqs Json.Serializable
  #  we should implicity add it if not declared
  include ToJson
  
  attr_accessor :quux
  attr_accessor :baz
  attr_accessor :foo
  
  def initialize
    @foo  = "bar"
    @quux = 1
    @baz  = true
  end
end

g = Group.new
## TODO: infer when to pass null/preemitted vars to out parameters if omitted
puts Json.gobject_to_data(g.members[0], nil);
data = Test.new.to_json 
# FXIME: big sad, wants to set values of RbValue when more than one type: 
# also, makes many hashmaps that get declared and ammended...., and, shouldn't even declare or ammend any
# {foo: "bar", quux: 1, baz: true}.to_json
parser = Json::Parser.new();
parser.load_from_data(data, -1)
root = parser.get_root().get_object();
puts jsget(root, "foo")
puts jsget(root, "quux")
puts jsget(root, "baz")

## Essentialy JSON.parse
## and, JSON.parse(data, type: SomeObject) should
obj = JSONObjectImplementor.new(data)
## TODO: obj['foo'] => get("foo")
# p obj['foo']

# provide any.to_json (primitives in transpile stage ideally. already have literal hash of same type... need for Array literal as well), Objects, we know property and types, Array, Hash and RbValue types could be in stdlib
# JSON.parse in transpile stage ideally, (for objects mimic Hash<K,V> obj[k] => val could exist with RbValue, primitives)
# fix big sad
# implicit interface inheriting
# interface properties somehow in the implementor
# infer when to pass null/preemitted vars to out parameters if omitted
