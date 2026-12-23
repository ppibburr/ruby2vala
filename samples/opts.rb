#require 'optparse'

output = "out.txt"
verbose = false
count = 1

opts = OptionParser.new do |o|
  o.banner = "Usage: app [options] <files...>"
  o.on("-o", "--output FILE", "Output path") { |v| output = v }
  o.on("-v", "--verbose", "Enable verbose mode") { verbose = true }
  o.on("-n", "--count NUM", "Repeat count") { |v| count = v.to_i } # v.to_i failed ? ... we have that in precompile :(
end

a = "foo"
if a.index('g')
  p :invalid_index
end

if a.index('o')
  p :valid_index
end

if a.index('g') >= 0
  p :invalid_index2
end

if a.index('o') >= 0
  p :valid_index2
end

begin
  files = opts.parse!
  puts "output=#{output} verbose=#{verbose} count=#{count} files=#{files.join(',')}"
rescue => e
  puts e.message
  puts opts
end

