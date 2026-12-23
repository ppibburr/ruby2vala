# @generic [T]
class GenericsImpl
  # @return [T]
  def get_a_t()
    return @t
  end
  
  # @param a_t [T]
  def set_a_t(a_t)
    @t = a_t
  end
  
  # @generic [K]
  # @param a_k [K]
  def use_k a_k
    return (Integer >> a_k).to_s
  end

  # @generic [K]
  # @param k [K]
  # @return [K]
  def return_k k
    return k
  end
end

gi = GenericsImpl[String].new()
gi.use_k(1)
# so, it compiled, and ran...notice isn't return_k<...> ?
puts gi.method(:return_k).generic_call(String, "K")
