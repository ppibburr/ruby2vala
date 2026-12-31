class Resets < [
    :all,
    bold: 22,
    fore: 39,
    back: 49,
    none: 100
  ]
end

class Color < [
    :black,
    :red,
    :green,
    :yellow,
    :blue,
    :magenta,
    :cyan,
    :white,
    :default
  ]

end

class Graphics < [
    bold:   1,
    blink:  5,
    invert: 7
  ]

end

class ColorString < {
    str: String
  }

  def << ostr
    str << ostr
    return self
  end
  
  def % obj
    str.replace(str % obj)
    return self
  end
  
  def to_s
    return str
  end
  
  def bold(str="", reset: Reset::ALL)
    post = ""
    post = "\[#{reset.to_i}m" if reset != :none
    
    return "%s%s%s" % ["\e[#{Graphics::BOLD.to_i}m", str, post] 
  end
  
  # bang methods clear to defaults first
  def bold! str="", reset: Reset::ALL
    # prepend ALL
    pre = ""
    pre = "\[#{Reset::ALL.to_i}m"
    return "%s" % [pre, bold(str, reset: reset)]
  end
  
  def invert(str="", reset: Reset::ALL)
    post = ""
    post = "\[#{reset.to_i}m" if reset != :none
    
    return "%s%s%s" % ["\e[#{Graphics::INVERT.to_i}m", str, post] 
  end
  
  # bang methods clear to defaults first
  def invert! str="", reset: Reset::ALL
    # prepend ALL
    pre = ""
    pre = "\[#{Reset::ALL.to_i}m"
    return "%s" % [pre, invert(str, reset: reset)]
  end

  def cell(str, foreground: Color::DEFAULT, background: Color::DEFAULT)
    post = "\[#{reset.to_i}m"
    
    return "%s%s" % [str, post]
  end

  def cell!(str, foreground: Color::DEFAULT, background: Color::DEFAULT)
    pre = "\[#{Reset::ALL.to_i}m"
    
    return cell("%s%s" % [pre, str])
  end
end

# @type [ColorString]
msg = {str: ""}

msg.bold("bold text", reset: false)
msg.cell("bold red on blue", :red, :blue)
msg.clear(:foreground, :background) << "bold text"

msg.cell!("red on blue", :red, :blue)

msg.invert("inverted text") << "plain text" << 
msg.invert("inverted text", reset: false) <<
"more inverted text" << msg.clear(:all)

puts msg
