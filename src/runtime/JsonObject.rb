# @namespace RubyRuntime
package "json-glib-1.0"

class JsonObject < GLib::Object
  # @param node [Json.Node?]
  def initialize(node = nil)
    # @type [Json.Node?]
    @_node = nil
    if node != nil
      @_node = node.copy
    end
  end

  # @param json_str [String]
  # @return [JsonObject]
  def self.parse(json_str)
    parser = Json::Parser.new
    parser.load_from_data(json_str, -1)
    return JsonObject.new(parser.get_root)
  end

  # @param key [RbValue]
  # @return [JsonObject?]
  def [](key)
    return nil if @_node == nil

    if key.is_string && @_node.get_node_type == Json::NodeType::OBJECT
      obj = @_node.get_object
      k = key.to_s
      return JsonObject.new(obj.get_member(k)) if obj.has_member(k)
      return nil
    end

    if key.is_int && @_node.get_node_type == Json::NodeType::ARRAY
      arr = @_node.get_array
      idx = key.to_i
      len = Int64 >> arr.get_length
      idx = len + idx if idx < 0
      if idx >= 0 && idx < len
        uidx = CUInt >> idx
        return JsonObject.new(arr.get_element(uidx))
      end
      return nil
    end

    return nil
  end

  # @param key [RbValue]
  # @param val [RbValue]
  def []=(key, val)
    if @_node == nil
      if key.is_int
        @_node = Json::Node.new(Json::NodeType::ARRAY)
        @_node.set_array(Json::Array.new)
      else
        @_node = Json::Node.new(Json::NodeType::OBJECT)
        @_node.set_object(Json::Object.new)
      end
    end

    # @type [Json.Node]
    vnode = Json::Node.new(Json::NodeType::VALUE)
    if val.is_nil
      vnode = Json::Node.new(Json::NodeType::NULL)
    elsif val.is_int
      vnode.set_int(val.to_i)
    elsif val.is_float
      vnode.set_double(val.to_f)
    elsif val.is_bool
      vnode.set_boolean(val.to_b)
    else
      vnode.set_string(val.to_s)
    end

    if key.is_string && @_node.get_node_type == Json::NodeType::OBJECT
      @_node.get_object.set_member(key.to_s, vnode)
    elsif key.is_int && @_node.get_node_type == Json::NodeType::ARRAY
      arr = @_node.get_array
      idx = key.to_i
      len = Int64 >> arr.get_length
      if idx >= len
        while (Int64 >> arr.get_length) < idx
          arr.add_null_element
        end
        arr.add_element(vnode)
      elsif idx >= 0
        new_arr = Json::Array.new
        i = 0
        while i < len
          if i == idx
            new_arr.add_element(vnode)
          else
            ui = CUInt >> i
            new_arr.add_element(arr.get_element(ui).copy)
          end
          i += 1
        end
        @_node.set_array(new_arr)
      end
    end
  end

  # @return [Boolean]
  def nil?
    return @_node == nil || @_node.get_node_type == Json::NodeType::NULL
  end

  # @return [Boolean]
  def object?
    return @_node != nil && @_node.get_node_type == Json::NodeType::OBJECT
  end

  # @return [Boolean]
  def array?
    return @_node != nil && @_node.get_node_type == Json::NodeType::ARRAY
  end

  # @param key [String]
  # @return [Boolean]
  def has_key?(key)
    return object? && @_node.get_object.has_member(key)
  end

  # @return [Array<String>]
  def keys
    # @type [Array<String>]
    list = []
    if object?
      @_node.get_object.foreach_member do |_obj, k, _node|
        list << k
      end
    end
    return list
  end

  # @return [Integer]
  def length
    return Int64 >> @_node.get_array.get_length if array?
    return Int64 >> @_node.get_object.get_size if object?
    return 0
  end

  # @return [Integer]
  def size
    return length
  end

  # @return [Array<JsonObject>]
  def to_a
    # @type [Array<JsonObject>]
    list = []
    if array?
      arr = @_node.get_array
      i = 0
      len = Int64 >> arr.get_length
      while i < len
        ui = CUInt >> i
        list << JsonObject.new(arr.get_element(ui))
        i += 1
      end
    end
    return list
  end

  # @return [Integer]
  def to_i
    return 0 if @_node == nil || @_node.get_node_type != Json::NodeType::VALUE
    vt = @_node.get_value_type
    return @_node.get_int if vt == typeof(Int64)
    return Int64 >> @_node.get_double if vt == typeof(Double)
    return @_node.get_string.to_i if vt == typeof(String)
    return (@_node.get_boolean ? 1 : 0) if vt == typeof(Bool)
    return 0
  end

  # @return [Float]
  def to_f
    return 0.0 if @_node == nil || @_node.get_node_type != Json::NodeType::VALUE
    vt = @_node.get_value_type
    return @_node.get_double if vt == typeof(Double)
    return Float >> @_node.get_int if vt == typeof(Int64)
    return @_node.get_string.to_f if vt == typeof(String)
    return 0.0
  end


  # @return [Boolean]
  def to_b
    return false if nil?
    if @_node.get_node_type == Json::NodeType::VALUE && @_node.get_value_type == typeof(Bool)
      return @_node.get_boolean
    end
    return true
  end

  # @return [String]
  def to_s
    return "nil" if nil?
    if @_node.get_node_type == Json::NodeType::VALUE
      vt = @_node.get_value_type
      return @_node.get_string if vt == typeof(String)
      return @_node.get_int.to_s if vt == typeof(Int64)
      return @_node.get_double.to_s if vt == typeof(Double)
      return @_node.get_boolean.to_s if vt == typeof(Bool)
    end
    return Json.to_string(@_node, false)
  end

  def to_string
    return to_s
  end

  # @param pretty [Boolean]
  # @return [String]
  def to_json(pretty = false)
    return "null" if @_node == nil
    return Json.to_string(@_node, pretty)
  end
end
