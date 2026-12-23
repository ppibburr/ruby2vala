tmp_dir = "/tmp/r2v_file_test_dir"
tmp_file = "#{tmp_dir}/sample.txt"

## Dir.mkdir_p(tmp_dir) `mkdir` ?
FileUtils.mkdir_p(tmp_dir)

## fail no-such file
File.write(tmp_file, "12345")

raise "Expected FileTest.exist?(tmp_dir) to be true" if !FileTest.exist?(tmp_dir)
raise "Expected FileTest.directory?(tmp_dir) to be true" if !FileTest.directory?(tmp_dir)
raise "Expected FileTest.file?(tmp_dir) to be false" if FileTest.file?(tmp_dir)

raise "Expected FileTest.exists?(tmp_file) to be true" if !FileTest.exists?(tmp_file)
raise "Expected FileTest.file?(tmp_file) to be true" if !FileTest.file?(tmp_file)
raise "Expected FileTest.directory?(tmp_file) to be false" if FileTest.directory?(tmp_file)

sz = FileTest.size(tmp_file)
puts "Expected FileTest.size(tmp_file) == 5, got #{sz}"
## no error reported atm, but can't run due the above ##
raise "Expected FileTest.size(tmp_file) == 5, got #{sz}" if sz != 5

missing = "/tmp/r2v_definitely_does_not_exist_12345"
raise "Expected FileTest.exist?(missing) to be false" if FileTest.exist?(missing)

File.delete(tmp_file)
Dir.rmdir(tmp_dir)

puts "test_file_test OK"
