require "etc"

login = Etc.getlogin
raise "Expected non-empty Etc.getlogin" if login == nil || login.length == 0

procs = Etc.nprocessors
raise "Expected Etc.nprocessors >= 1, got #{procs}" if procs < 1

pw = Etc.getpwuid
raise "Expected pw.name.length > 0" if pw.name.length == 0
raise "Expected pw.dir.length > 0" if pw.dir.length == 0

pw_by_name = Etc.getpwnam(pw.name)
raise "Expected Etc.getpwnam(#{pw.name}) != nil" if pw_by_name == nil
raise "Expected matching uid" if pw_by_name.uid != pw.uid

gr = Etc.getgrgid(pw.gid)
raise "Expected Etc.getgrgid(#{pw.gid}) != nil" if gr == nil
puts "passed gr != nil"
# Thread.sleep + Enumerable on Generator
elapsed_check = Thread.sleep(0.01)
raise "Expected Thread.sleep(0.01) == 0.01" if elapsed_check != 0.01
puts "passed Thread.sleep"
g = Generator.new do
  (1..5).each do |i|
    defer(i)
  end
end
puts "Generator OK"

evens = g.select { |x| (x % 2) == 0 }
puts "g.select ?" # not emitted
raise "Expected 2 evens from Generator#select" if evens.length != 2 || evens[0] != 2 || evens[1] != 4

puts "test_etc OK"
