# @namespace Ruby
package "glib-2.0"

# @namespace Ruby
class Time
  # @type [GLib.DateTime]
  attr_reader :dt

  # @param dt [GLib.DateTime?]
  def initialize(dt = nil)
    if dt != nil
      @dt = dt
    else
      @dt = GLib::DateTime.new_now_local
    end
  end

  # @return [Time]
  def self.now
    return Time.new(GLib::DateTime.new_now_local)
  end

  # @param year [Integer]
  # @param month [Integer]
  # @param day [Integer]
  # @param hour [Integer]
  # @param min [Integer]
  # @param sec [Float]
  # @return [Time]
  def self.utc(year, month = 1, day = 1, hour = 0, min = 0, sec = 0.0)
    return Time.new(GLib::DateTime.new_utc(CInt >> year, CInt >> month, CInt >> day, CInt >> hour, CInt >> min, sec))
  end

  # @param year [Integer]
  # @param month [Integer]
  # @param day [Integer]
  # @param hour [Integer]
  # @param min [Integer]
  # @param sec [Float]
  # @return [Time]
  def self.local(year, month = 1, day = 1, hour = 0, min = 0, sec = 0.0)
    return Time.new(GLib::DateTime.new_local(CInt >> year, CInt >> month, CInt >> day, CInt >> hour, CInt >> min, sec))
  end

  # @param seconds [Integer]
  # @return [Time]
  def self.at(seconds)
    return Time.new(GLib::DateTime.new_from_unix_local(seconds))
  end

  # @param iso_str [String]
  # @return [Time?]
  def self.parse(iso_str)
    parsed = GLib::DateTime.new_from_iso8601(iso_str, nil)
    return parsed != nil ? Time.new(parsed) : nil
  end

  # Add seconds: `t + 60` or `t + 1.5`
  # @param seconds [Float]
  # @return [Time]
  def +(seconds)
    return Time.new(@dt.add_seconds(seconds))
  end

  # Subtract seconds: `t - 60` or `t - 1.5`
  # @param seconds [Float]
  # @return [Time]
  def -(seconds)
    return Time.new(@dt.add_seconds(-seconds))
  end

  # Difference between two Times in seconds: `t2 - t1`
  # @param other [Time]
  # @return [Float]
  def -(other)
    usec_diff = @dt.difference(other.dt)
    return usec_diff / 1000000.0
  end

  # Comparison: enables `<`, `<=`, `>`, `>=`, `==`, `!=`, `<=>`
  # @param other [Time]
  # @return [Integer]
  def <=>(other)
    return @dt.compare(other.dt)
  end

  # @return [Integer]
  def year
    return @dt.get_year
  end

  # @return [Integer]
  def month
    return @dt.get_month
  end

  # @return [Integer]
  def day
    return @dt.get_day_of_month
  end

  # @return [Integer]
  def hour
    return @dt.get_hour
  end

  # @return [Integer]
  def min
    return @dt.get_minute
  end

  # @return [Integer]
  def sec
    return @dt.get_second
  end

  # @return [Float]
  def subsec
    return @dt.get_microsecond / 1000000.0
  end

  # @return [Integer]
  def wday
    dow = @dt.get_day_of_week
    return dow == 7 ? 0 : dow
  end

  # @return [Integer]
  def yday
    return @dt.get_day_of_year
  end

  # @return [Integer]
  def to_i
    return @dt.to_unix
  end

  # @return [Float]
  def to_f
    return @dt.to_unix + (@dt.get_microsecond / 1000000.0)
  end

  # @param fmt [String]
  # @return [String]
  def strftime(fmt)
    return @dt.format(fmt) || ""
  end

  # @return [String]
  def iso8601
    return @dt.format_iso8601 || ""
  end

  # @return [String]
  def to_s
    return @dt.format("%Y-%m-%d %H:%M:%S %z") || ""
  end
end
