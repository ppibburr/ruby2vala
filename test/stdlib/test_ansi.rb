require 'ansi'
msg = Ruby::Ansi::AnsiString.new
msg.bold("bold text", Ansi::Reset::NONE)
   .cell("red on blue", Ansi::Color::RED, Ansi::Color::BLUE)
   .clear(Ansi::Reset::FORE) << "plain text"
   
p msg.to_s.inspect
puts msg.to_s
