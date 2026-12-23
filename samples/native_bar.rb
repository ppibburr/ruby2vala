require "bar"

quux = Bar::Quux.new
Bar::Quux.perform(quux)
quux.other = "from native ruby2vala"
puts quux.other
