# @namespace Ruby

# @generic [T]
# @namespace Ruby
class Set < GLib::Object
  def initialize
    # @type [Gee.HashSet<T>]
    @_set = Gee::HashSet.new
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
  def |(other) # <-- this method seems fine
    # @type [Set<T>]
    outt = Set.new    # NOTE: can not use `out` yet, in vala is error, need to mangle
    for x in @_set
      outt.add(x)
    end
    for y in other.to_a
      outt.add(y)
    end
    return outt
  end

  # Intersection (`set_a & set_b`)
  # @param other [Set<T>]
  # @return [Set<T>]
  def &(other)
    # @type [Set<T>]
    outt = Set.new
    other_items = other.to_a
    for x in @_set
      outt.add(x) if other_items.contains(x)
    end
    return outt
  end

  # Difference (`set_a - set_b`)
  # @param other [Set<T>]
  # @return [Set<T>]
  def -(other)
    # @type [Set<T>]
    outt = Set.new
    other_items = other.to_a
    for x in @_set
      outt.add(x) unless other_items.contains(x)
    end
    return outt
  end

end

# as well, we'll ad TODO, why .size .empty didn't work
