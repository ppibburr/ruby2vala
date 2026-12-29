require 'time'

now = Time.now
earlier = now - (60*60*1)
diff = now-earlier
p diff

loop = GLib::MainLoop.new

GLib::Timeout.add 1000 do
  p Time.now - now
  loop.quit
  next false
end

loop.run


