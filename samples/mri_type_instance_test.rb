require 'ruby_gi'

RubyGI.bind("TypeInstanceTest")

class TITestObject < GLib::Object
  type_register
  include TypeInstanceTest::IFace
  include TypeInstanceTest::IFaceIsIFaceObject
  
  attr_accessor :quux
  install_property GLib::Param::String.new(
    'quux',nil,nil,
    nil,
     224 | GLib::Param::READABLE | GLib::Param::WRITABLE
  )
    
  attr_accessor :type_instance
  install_property GLib::Param::TypeInstance.new(
    'type-instance',nil,nil,
    TypeInstanceTest::TypeInstance,
    224 | GLib::Param::READABLE | GLib::Param::WRITABLE
  )  
  
  def initialize
    super
    @quux = "mri"
  end
end

obj = TITestObject.new
p obj # => <TITestObject>
p obj.quux #=> nil
p obj.type_instance #=> <TypeInstance>
obj.type_instance = TypeInstanceTest::TypeInstance.new
p obj.type_instance.prop1 #=> 3
p TypeInstanceTest.use_iface(obj) == 3 #=> true
p TypeInstanceTest.use_iface2(obj) == "mri" #=> true
