# Comprehensive String & string-collection test suite

# 1. Basic properties, case, and whitespace
s = "  Hello, Ruby2Vala!  \n"
raise "strip failed" if s.strip != "Hello, Ruby2Vala!"
raise "lstrip failed" if s.lstrip != "Hello, Ruby2Vala!  \n"
raise "rstrip failed" if s.rstrip != "  Hello, Ruby2Vala!"
raise "chomp failed" if "line\n".chomp != "line"
raise "upcase failed" if "abc".upcase != "ABC"
raise "downcase failed" if "ABC".downcase != "abc"
raise "empty? failed" if !"".empty? || "a".empty?
raise "length failed" if "hello".length != 5

# 2. Prefix, suffix, search, and indexing
path = "/api/v1/users/42"
raise "start_with? failed" if !path.start_with?("/api")
raise "end_with? failed" if !path.end_with?("/42")
raise "include? failed" if !path.include?("users")
raise "index failed" if path.index("v1") != 5
raise "rindex failed" if path.rindex("/") != 13
raise "[] char/slice failed" if path[1, 3] != "api"

# 3. Substitution & formatting
header = "X-Forwarded-For"
normalized = "HTTP_#{header.upcase.gsub("-", "_")}"
raise "gsub failed: #{normalized}" if normalized != "HTTP_X_FORWARDED_FOR"
raise "sub failed" if "foo bar foo".sub("foo", "baz") != "baz bar foo"

# 4. Split & Array<String>#join (verifying non-null-terminated Gee.ArrayList<string> join)
parts = "a,b,c".split(",")
raise "split length failed" if parts.length != 3
raise "join with sep failed" if parts.join("-") != "a-b-c"
raise "join empty sep failed" if parts.join("") != "abc"
raise "join default sep failed" if parts.join != "abc"

# @type [Array<String>]
chunks = []
chunks << "HTTP/1.1 200 OK\r\n"
chunks << "Content-Type: text/plain\r\n\r\n"
chunks << "hello"
joined = chunks.join("")
raise "multi-chunk join failed: #{joined}" if joined != "HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\n\r\nhello"

# 5. String#inspect escaping (quotes, backslashes, newlines, tabs, nil)
raw = "hello \"world\"\nline\\two\t!"
inspected = raw.inspect
expected = "\"hello \\\"world\\\"\\nline\\\\two\\t!\""
raise "inspect escaping failed: got #{inspected}, expected #{expected}" if inspected != expected

# @type [String?]
maybe_nil = nil
raise "nullable String#inspect failed" if maybe_nil.inspect != "nil"

# 6. Interpolation & concatenation
user = "alice"
role = "admin"
msg = "user=#{user}, role=#{role}, len=#{user.length}"
raise "interpolation failed: #{msg}" if msg != "user=alice, role=admin, len=5"

puts "test_string OK"
