# @namespace Ruby::Ansi
class Reset < [
  :all,
  bold: 22,
  italic: 23,
  underline: 24,
  blink: 25,
  invert: 27,
  fore: 39,
  back: 49,
  none: 100
]
end

# @namespace Ruby::Ansi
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

# @namespace Ruby::Ansi
class Graphics < [
  bold: 1,
  dim: 2,
  italic: 3,
  underline: 4,
  blink: 5,
  invert: 7
]
end

# High-performance ANSI escape sequence builder backed by `GLib.StringBuilder`
# @namespace Ruby::Ansi
class AnsiString # < RubyFullObject
  <<~VALA
    private GLib.StringBuilder _buf;
  VALA

  # @param initial [String]
  def initialize(initial = "")
    <<~VALA
      this._buf = new GLib.StringBuilder (initial);
    VALA
  end

  # @param str [String]
  # @return [Ansi::AnsiString]
  def <<(str)
    <<~VALA
      this._buf.append (str);
    VALA
    return self
  end

  # @param text [String]
  # @param reset [Reset]
  # @return [Ansi::AnsiString]
  def bold(text = "", reset = Reset::ALL)
    <<~'VALA'
      this._buf.append_printf ("\x1b[%dm%s", (int) Graphics.BOLD, text);
      if (reset != Reset.NONE) {
        this._buf.append_printf ("\x1b[%dm", (int) reset);
      }
    VALA
    return self
  end

  # @param text [String]
  # @param reset [Reset]
  # @return [Ansi::AnsiString]
  def bold!(text = "", reset = Reset::ALL)
    clear(Reset::ALL)
    return bold(text, reset)
  end

  # @param text [String]
  # @param reset [Reset]
  # @return [Ansi::AnsiString]
  def invert(text = "", reset = Reset::ALL)
    <<~'VALA'
      this._buf.append_printf ("\x1b[%dm%s", (int) Graphics.INVERT, text);
      if (reset != Reset.NONE) {
        this._buf.append_printf ("\x1b[%dm", (int) reset);
      }
    VALA
    return self
  end

  # @param text [String]
  # @param reset [Reset]
  # @return [Ansi::AnsiString]
  def invert!(text = "", reset = Reset::ALL)
    clear(Reset::ALL)
    return invert(text, reset)
  end

  # @param text [String]
  # @param foreground [Color]
  # @param background [Color]
  # @param reset [Reset]
  # @return [Ansi::AnsiString]
  def cell(text, foreground = Color::DEFAULT, background = Color::DEFAULT, reset = Reset::ALL)
    <<~'VALA'
      int fg = (foreground == Color.DEFAULT) ? 39 : (30 + (int) foreground);
      int bg = (background == Color.DEFAULT) ? 49 : (40 + (int) background);
      this._buf.append_printf ("\x1b[%d;%dm%s", fg, bg, text);
      if (reset != Reset.NONE) {
        this._buf.append_printf ("\x1b[%dm", (int) reset);
      }
    VALA
    return self
  end

  # @param text [String]
  # @param foreground [Color]
  # @param background [Color]
  # @param reset [Reset]
  # @return [Ansi::AnsiString]
  def cell!(text, foreground = Color::DEFAULT, background = Color::DEFAULT, reset = Reset::ALL)
    clear(Reset::ALL)
    return cell(text, foreground, background, reset)
  end

  # @param code [Reset]
  # @return [Ansi::AnsiString]
  def clear(code = Reset::ALL)
    <<~'VALA'
      if (code != Reset.NONE) {
        this._buf.append_printf ("\x1b[%dm", (int) code);
      }
    VALA
    return self
  end
  
  # @return [String]
  def to_s
    res = ""
    <<~VALA
      res = this._buf.str;
    VALA
    return res
  end
end




