# @namespace TypeInstanceTest
module IFace
  # @type [String]
  attr_accessor :quux 
end

module IFaceObject
  include Moof
  include GLib::Object
end

class TypeInstance
  include Foo
  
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
    @quux = :quux
  end
end
