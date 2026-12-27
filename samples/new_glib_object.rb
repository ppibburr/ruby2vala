class Foo < RubyFullObject
  def moof
    return 1
  end
end

foo = Foo.as?(GLib::Object.new(typeof(Foo)))
if foo
  p foo.moof
end
#=> 1
