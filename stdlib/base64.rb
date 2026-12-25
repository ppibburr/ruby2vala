# @namespace Ruby
class Base64 < GLib::Object
  # @param bin [String]
  # @return [String]
  def self.strict_encode64(bin)
    return GLib::Base64.encode(bin.data)
  end

  # @param str [String]
  # @return [String]
  def self.strict_decode64(str)
    bytes = GLib::Base64.decode(str)
    # @type [String]
    res = ""
    """
    res = (string) bytes;
    """
    return res
  end

  # @param bin [String]
  # @return [String]
  def self.encode64(bin)
    raw = strict_encode64(bin)
    out = ""
    i = 0
    while i < raw.length
      take = (raw.length - i) < 60 ? (raw.length - i) : 60
      out = out + raw[i, take] + "\n"
      i += 60
    end
    return out
  end

  # @param str [String]
  # @return [String]
  def self.decode64(str)
    cleaned = str.gsub("\n", "").gsub("\r", "")
    return strict_decode64(cleaned)
  end

  # @param bin [String]
  # @param padding [Boolean]
  # @return [String]
  def self.urlsafe_encode64(bin, padding = true)
    s = strict_encode64(bin).gsub("+", "-").gsub("/", "_")
    if !padding
      while s.end_with?("=")
        s = s[0, s.length - 1]
      end
    end
    return s
  end

  # @param str [String]
  # @return [String]
  def self.urlsafe_decode64(str)
    s = str.gsub("-", "+").gsub("_", "/")
    rem = s.length % 4
    if rem == 2
      s = s + "=="
    elsif rem == 3
      s = s + "="
    end
    return strict_decode64(s)
  end
end
