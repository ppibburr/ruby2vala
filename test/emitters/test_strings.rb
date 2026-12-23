s = "  Hello, Ruby2Vala!  "
trimmed = s.strip
raise "Expected strip == 'Hello, Ruby2Vala!'" if trimmed != "Hello, Ruby2Vala!"
raise "Expected upcase" if "abc".upcase != "ABC"
raise "Expected downcase" if "XYZ".downcase != "xyz"

parts = "a,b,c".split(",")
raise "Expected split length == 3" if parts.length != 3
raise "Expected parts[1] == 'b'" if parts[1] != "b"

replaced = "foo bar foo".gsub("foo", "baz")
raise "Expected gsub == 'baz bar baz'" if replaced != "baz bar baz"

raise "Expected start_with?" if !trimmed.start_with?("Hello")
raise "Expected end_with?" if !trimmed.end_with?("Vala!")
raise "Expected include?" if !trimmed.include?("Ruby")

raise "Expected index == 7" if trimmed.index("Ruby") != 7
raise "Expected missing index == nil" if trimmed.index("Missing") != nil
raise "Expected rindex == 7" if "abracadabra".rindex("abr") != 7

raise "Expected slice [0, 5] == 'Hello'" if trimmed[0, 5] != "Hello"
raise "Expected range [0..4] == 'Hello'" if trimmed[0..4] != "Hello"

formatted = "%s=%d" % ["count", 42]
raise "Expected formatted == 'count=42', got #{formatted}" if formatted != "count=42"

puts "test_strings OK"
