# @namespace TypeInstanceTest

class TypeInstance
  attr_reader :prop1
  def initialize
    @prop1 = 3
  end
end


# @namespace TypeInstanceTest
module IFace
  include GLib::Object
  # @type [String]
  attr_accessor :quux 
  # @type [TypeInstance]
  attr_accessor :type_instance;
end

# @namespace TypeInstanceTest
module IFaceIsIFaceObject
  include IFace
  include GLib::Object
end

# @namespace TypeInstanceTest
class Object
  include IFaceIsIFaceObject
  
  # @property
  # @get
  def self.baz
    return @@_baz
  end
  
  # @property
  # @set
  def self.baz= v
    @@_baz = v
  end
  
  def initialize
    @quux          = :quux
    @type_instance = TypeInstance.new 
  end
end

# @namespace TypeInstanceTest
# @param iface [IFace]
def self.use_iface iface
  return iface.type_instance.prop1
end

# @namespace TypeInstanceTest
# @param iface [IFace]
def self.use_iface2 iface
  return iface.quux
end
