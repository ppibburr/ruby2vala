require "stringio"

# 1. Writing, chaining <<, puts, print, and reading back
sio = StringIO.new
sio.write("Hello")
sio << ", " << "World"
sio.puts("!")
sio.print("line2")

raise "Expected sio.string == 'Hello, World!\\nline2'" if sio.string != "Hello, World!\nline2"
raise "Expected sio.pos == 19" if sio.pos != 19
raise "Expected sio.eof? == true" if !sio.eof?

sio.rewind
raise "Expected sio.pos == 0 after rewind" if sio.pos != 0
raise "Expected sio.eof? == false after rewind" if sio.eof?

first_line = sio.gets
raise "Expected first_line == 'Hello, World!\\n', got '#{first_line}'" if first_line != "Hello, World!\n"

second_line = sio.gets
raise "Expected second_line == 'line2', got '#{second_line}'" if second_line != "line2"
raise "Expected sio.gets at EOF == nil" if sio.gets != nil

# 2. Partial reads, seek, getc, ungetc, overwrite in-place
sio2 = StringIO.new("abcdef")
raise "Expected read(2) == 'ab'" if sio2.read(2) != "ab"
raise "Expected getc == 'c'" if sio2.getc != "c"

sio2.ungetc("X")
raise "Expected read(2) == 'Xd' after ungetc" if sio2.read(2) != "Xd"

sio2.seek(1, 0)
sio2.write("YZ")
raise "Expected sio2.string == 'aYZdef', got '#{sio2.string}'" if sio2.string != "aYZdef"

# 3. readlines & each_line
sio3 = StringIO.new("one\ntwo\nthree")
lines = sio3.readlines
raise "Expected 3 lines" if lines.length != 3
raise "Expected lines[1] == 'two\\n'" if lines[1] != "two\n"

sio3.rewind
collected = []
sio3.each_line do |ln|
  collected << ln.strip
end
raise "Expected collected.join(',') == 'one,two,three'" if collected.join(",") != "one,two,three"

# 4. truncate, close, and StringIO.open block auto-close
sio4 = StringIO.new("123456")
sio4.truncate(3)
raise "Expected truncated string == '123'" if sio4.string != "123"
sio4.close
raise "Expected sio4.closed? == true" if !sio4.closed?

opened_ref = StringIO.open("initial") do |io|
  io.seek(0, 2)
  io.write("_end")
  raise "Expected io.string == 'initial_end'" if io.string != "initial_end"
end
raise "Expected StringIO.open to close stream after block" if !opened_ref.closed?

puts "test_stringio OK"
