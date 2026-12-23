require 'time'

now = Time.now
earlier = now - (60*60*1)
diff = now-earlier
p diff
