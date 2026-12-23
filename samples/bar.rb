# @namespace Bar
class Quux
  attr_writer :moof
  # @type [String]
  attr_accessor :baz
  
  # @type [String]
  attr_accessor :other # mri can quux.other = "..."
  
  def initialize
    @moof = "foo" # is string
    @baz = nil # is string?
  end
    
  # @param what [String]
  def say what
    puts what
  end
  
  def to_s
    "moof: #{@moof}"
  end
  
  def a_str
    return "a string"
  end
  
  # @param quux [Quux]
  def self.perform quux
    quux.say "hi"
    puts quux.a_str
    
    return true
  end
end
