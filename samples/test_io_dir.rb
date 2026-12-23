
tmp_dir = "/tmp/r2v_io_dir_test"
Dir.mkdir(tmp_dir)
puts "Dir exists? #{FileTest.directory?(tmp_dir)}"

file_a = "#{tmp_dir}/hello.txt"
file_b = "#{tmp_dir}/notes.md"

File.open(file_a, "w") do |f|
  f.puts("line one")
  f.puts("line two")
end

File.write(file_b, "markdown body\n")

f = File.new(file_a, "r")
puts "First line: #{f.gets.strip}"
puts "Pos after line 1: #{f.pos}"
f.rewind
puts "Rewound pos: #{f.pos}"
puts "Full read:\n#{f.read}"
puts "EOF? #{f.eof?}"
f.close
puts "Closed? #{f.closed?}"

puts "Children: #{Dir.children(tmp_dir).join(", ")}"
puts "Txt glob: #{Dir.glob("*.txt", tmp_dir).join(", ")}"

Dir.open(tmp_dir) do |d|
  while true
    entry = d.read
    break if entry == nil
    puts "Streamed dir entry: #{entry}"
  end
end

Dir.glob("*.*").each do |ff|
  puts ff
end

File.delete(file_a)
File.delete(file_b)
Dir.rmdir(tmp_dir)
puts "Cleaned up? #{!FileTest.exist?(tmp_dir)}"
