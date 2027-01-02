require "io"
require "open3"

# 1. Kernel#system + $?
ok = system("echo", "sys_ok")
raise "system failed" unless ok
raise "system exit status != 0" unless $? == 0

fail_ok = system("false")
p $?
raise "system('false') should be false" if fail_ok
raise "system('false') exit status != 1" unless $? == 1

# 2. Backticks and %x{...} + $?
out1 = `printf backtick_ok`
raise "backtick output mismatch" unless out1 == "backtick_ok"
raise "backtick exit status != 0" unless $? == 0

out2 = %x{printf percent_x_ok}
raise "%%x output mismatch" unless out2 == "percent_x_ok" # oof, printf invoked somewhere
raise "%%x exit status != 0" unless $? == 0  # oof, printf invoked somewhere

# 3. IO.popen (block + non-block)
pop_out = ""
IO.popen("printf popen_block_ok", "w") do |io| # write mode
  pop_out = io.read
end

raise "IO.popen block mismatch" unless pop_out == "popen_block_ok"
raise "IO.popen exit status != 0" unless $? == 0

io2 = IO.popen("printf 'line1\nline2\n'")
lines = []
while ln = io2.gets
  lines << ln.strip
end
io2.close

# Array == Other
raise "IO.popen gets mismatch" unless lines == ["line1", "line2"]

# 4. Open3.popen3 (stdin, stdout, stderr, wait_thr)
Open3.popen3("cat; printf err_stream >&2") do |stdin, stdout, stderr, wait_thr|
  stdin.puts("piped_input")
  stdin.close
  o = stdout.read.strip
  e = stderr.read.strip
  st = wait_thr.value
  raise "Open3 stdout mismatch: #{o}" unless o == "piped_input"
  raise "Open3 stderr mismatch: #{e}" unless e == "err_stream"
  raise "Open3 exit status != 0" unless st == 0
end

puts "test_process_control passed!"
