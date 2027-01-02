# @namespace Ruby

package "glib-2.0"

class URI < GLib::Object
  # @param scheme [String]
  # @param host [String]
  # @param port [Integer]
  # @param path [String]
  # @param query [String]
  # @param fragment [String]
  # @param raw [String]
  def initialize(scheme, host, port, path, query, fragment, raw)
    # @type [String]
    @_scheme = scheme
    # @type [String]
    @_host = host
    # @type [Integer]
    @_port = port
    # @type [String]
    @_path = path
    # @type [String]
    @_query = query
    # @type [String]
    @_fragment = fragment
    # @type [String]
    @_raw = raw
  end

  # @return [String]
  def scheme; return @_scheme; end

  # @return [String]
  def host; return @_host; end

  # @return [Integer]
  def port; return @_port; end

  # @return [String]
  def path; return @_path; end

  # @return [String]
  def query; return @_query; end

  # @return [String]
  def fragment; return @_fragment; end

  # @return [String]
  def to_s; return @_raw; end

  # @param str [String]
  # @return [URI]
  def self.parse(str)
    u = GLib::Uri.parse(str, GLib::UriFlags::NONE)
    sch = u.get_scheme || ""
    hst = u.get_host || ""
    prt = u.get_port
    pth = u.get_path || ""
    qry = u.get_query || ""
    frg = u.get_fragment || ""
    return URI.new(sch, hst, prt, pth, qry, frg, u.to_string)
  end

  # @param str [String]
  # @return [String]
  def self.encode_www_form_component(str)
    return GLib::Uri.escape_string(str, nil, false)
  end

  # @param str [String]
  # @return [String]
  def self.decode_www_form_component(str)
    return GLib::Uri.unescape_string(str) || str
  end
  
  # @param query_ [String]
  # @param map [Hash<String,String>?]
  def self.parse_params query_, map = {}    
    iter = GLib::UriParamsIter.new(query_, -1, "&", GLib::UriParamsFlags::WWW_FORM);

    key = ""; key = nil
    val = ""; val = nil
    while (iter.next(key, val))
        val = "" if val.nil?
        if block_given?
          a=[key,val]
          yield(a)
          key=a[0]; val = a[1];
        end
        map[key] = val if map
    end
    
    return map
  end
end
