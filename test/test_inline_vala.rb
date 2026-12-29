# Tests <<~VALA at program, class, and method scope, plus # @extern & standalone YARD symbol mapping

# 1. Program-scope <<~VALA defining C externs, structs, delegates, and native helpers
<<~VALA
  [CCode (cname = "abs", cheader_filename = "stdlib.h")]
  internal extern int r2v_c_abs (int x);

  namespace Ruby.InlineDemo {
    public struct Point2D {
      public int64 x;
      public int64 y;
    }

    public delegate int64 BinaryIntOp (int64 a, int64 b);

    public class NativeCalc : GLib.Object {
      public static int64 apply_op (int64 a, int64 b, BinaryIntOp op) {
        return op (a, b);
      }

      public static int64 manhattan (Point2D p) {
        return (p.x < 0 ? -p.x : p.x) + (p.y < 0 ? -p.y : p.y);
      }
    }
  }
VALA

# 2. Standalone comment-only YARD declarations (no dummy `def` or `class` stubs needed!)
# @method r2v_c_abs
# @param x [CInt]
# @return [CInt]

# @extern
# @delegate BinaryIntOp
# @namespace Ruby::InlineDemo
# @param a [Integer]
# @param b [Integer]
# @return [Integer]

# @struct Ruby::InlineDemo::Point2D
# @namespace Ruby::InlineDemo
# @field x [Integer]
# @field y [Integer]

# 3. `# @extern` class mapping external Vala static methods into Ruby
# @extern
# @namespace Ruby::InlineDemo
class NativeCalc < GLib::Object
  # @param a [Integer]
  # @param b [Integer]
  # @param &op [Ruby::InlineDemo::BinaryIntOp]
  # @return [Integer]
  def self.apply_op(a, b, &op); end

  # @param p [Ruby::InlineDemo::Point2D]
  # @return [Integer]
  def self.manhattan(p); end
end

# 4. Class-scope & multi-line method-scope <<~VALA
# @namespace Ruby::InlineDemo
class Accumulator < ObjectInstance
  <<~VALA
    private int64 _secret_offset = 10;
  VALA

  # @param val_in [Integer]
  # @return [Integer]
  def compute(val_in)
    out = 0
    <<~VALA
      int64 step1 = val_in + this._secret_offset;
      int64 step2 = step1 * 2;
      out = step2;
    VALA
    return out
  end
end

# Direct Ruby call to standalone `# @method r2v_c_abs`
raise "r2v_c_abs failed" if r2v_c_abs(-42) != 42

# Direct Ruby call to `# @extern` class + standalone `# @delegate BinaryIntOp` with Ruby block
sum = Ruby::InlineDemo::NativeCalc.apply_op(15, 27) do |a, b|
  a + b
end
raise "NativeCalc.apply_op failed: #{sum}" if sum != 42

# Direct Ruby struct creation (`# @struct Point2D`) + `# @extern` method call
pt = Ruby::InlineDemo::Point2D.new(x: -19, y: 23)
dist = Ruby::InlineDemo::NativeCalc.manhattan(pt)
raise "Point2D manhattan failed: #{dist}" if dist != 42

# Class-scope & multi-line method-scope <<~VALA
acc = Ruby::InlineDemo::Accumulator.new
val = acc.compute(11)
raise "Accumulator.compute failed: #{val}" if val != 42

puts "test_inline_vala OK"
