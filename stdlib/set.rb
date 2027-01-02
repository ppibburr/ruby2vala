# @namespace Ruby

# @generic [T]
# @namespace Ruby
class Set < GLib::Object
  <<~VALA
    protected Gee.HashSet<T> __set;
  VALA
  
  def initialize
    
    <<~VALA
      if (typeof (T) == typeof (int64)) {
        this.__set = new Gee.HashSet<T> ((Gee.HashDataFunc<T>) GLib.int64_hash, (Gee.EqualDataFunc<T>) GLib.int64_equal);
      } else {
        this.__set = new Gee.HashSet<T> ();
      }
    VALA
  end


  class << self
    # @generic [T]
    # @param *args [T]
    # @return [Set<T>]
    def [](*args)
      set = Set[T].new
      for i in args
        set.add i
      end
      return set
    end
  end

  # @param item [T]
  # @return [Set<T>]
  def add(item)
    @_set.add(item)
    return self
  end

  # @param item [T]
  # @return [Set<T>]
  def <<(item)
    @_set.add(item)
    return self
  end

  # @param item [T]
  # @return [Boolean]
  def delete(item)
    return @_set.remove(item)
  end

  # @param item [T]
  # @return [Boolean]
  def include?(item)
    return @_set.contains(item)
  end

  # @return [Integer]
  def size
    return @_set.method(:size)
  end

  # @return [Integer]
  def length
    @_set.method(:size)
  end

  # @return [Boolean]
  def empty?
    return @_set.method(:is_empty)
  end

  # @return [Set<T>]
  def clear
    @_set.clear
    return self
  end

  # @return [Array<T>]
  def to_a
    # @type [Gee.ArrayList<T>]
    res = Gee::ArrayList.new
    for item in @_set
      res.add(item)
    end
    return res
  end

  # @return [RubyRuntime::Enumerator<T>]
  def each
    <<~VALA
      return new RubyRuntime.Enumerator<T>.from_gee (this.__set.iterator ());
    VALA
  end

  # Union (`set_a | set_b`)
  # @param other [Set<T>]
  # @return [Set<T>]
  def |(other)
    # @type [Set<T>]
    out = Set.new
    for x in @_set
      out.add(x)
    end
    for y in other.to_a
      out.add(y)
    end
    return out
  end

  # Intersection (`set_a & set_b`)
  # @param other [Set<T>]
  # @return [Set<T>]
  def &(other)
    # @type [Set<T>]
    out = Set.new
    other_items = other.to_a
    for x in @_set
      out.add(x) if other_items.contains(x)
    end
    return out
  end

  # Difference (`set_a - set_b`)
  # @param other [Set<T>]
  # @return [Set<T>]
  def -(other)
    # @type [Set<T>]
    out = Set.new
    other_items = other.to_a
    for x in @_set
      out.add(x) unless other_items.contains(x)
    end
    return out
  end
end

# TODO: Allow `@_set.size` / `@_set.is_empty` directly without `.method(:size)` / `.method(:is_empty)`
# when `Gee.Collection<T>` properties are accessed on generic Gee collections.
