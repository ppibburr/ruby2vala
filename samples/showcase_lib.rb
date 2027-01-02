# @namespace Showcase

package "gio-2.0"
package "json-glib-1.0"
require "io"
require "open3"

class Metric < RubyFullObject
  attr_reader :name
  attr_accessor :value

  # @param name [String]
  # @param value [Integer]
  def initialize(name, value)
    @name = name
    @value = value
  end

  # @param other [Showcase::Metric]
  # @return [Showcase::Metric]
  def +(other)
    return Metric.new("#{@name}+#{other.name}", @value + other.value)
  end

  # @param other [Showcase::Metric]
  # @return [Integer]
  def <=>(other)
    return @value <=> other.value
  end

  # @return [String]
  def summary
    return "#{@name}=#{@value}"
  end
end

class Pipeline < RubyFullObject
  attr_reader :title

  # @param title [String]
  def initialize(title)
    @title = title
    @metrics = []
  end

  # @param m [Showcase::Metric]
  def add(m)
    @metrics << m
  end

  # @param idx [Integer]
  # @return [Showcase::Metric]
  def [](idx)
    return @metrics[idx]
  end

  # @return [Integer]
  def count
    return @metrics.length
  end

  # @param cmd [String]
  # @return [Array<String>]
  def capture_lines(cmd)
    out_lines = []
    Open3.popen3(cmd) do |stdin, stdout, stderr, wait_thr|
      stdin.close
      while line = stdout.gets
        trimmed = line.strip
        out_lines << trimmed if trimmed.length > 0
      end
      wait_thr.value
    end
    return out_lines
  end

  # @return [String]
  def to_json
    b = Json::Builder.new
    b.begin_object
    b.set_member_name("title")
    b.add_string_value(@title)
    b.set_member_name("count")
    b.add_int_value(@metrics.length)
    b.set_member_name("metrics")
    b.begin_array
    for m in @metrics
      b.begin_object
      b.set_member_name("name")
      b.add_string_value(m.name)
      b.set_member_name("value")
      b.add_int_value(m.value)
      b.end_object
    end
    b.end_array
    b.end_object

    gen = Json::Generator.new
    gen.set_root(b.get_root)
    return gen.to_data(nil)
  end
end

# @generic [T]
# param a [Array<T>]
# param b [Integer]
# @return [T]
def aget a, b
  return a[b]
end
