# 1. n.times
sum_times = 0
5.times do |i|
  sum_times += i
end
raise "Expected 5.times sum == 10, got #{sum_times}" if sum_times != 10

# 2. Inclusive & exclusive ranges
inc_sum = 0
(1..4).each do |n|
  inc_sum += n
end
raise "Expected (1..4).each sum == 10, got #{inc_sum}" if inc_sum != 10

exc_sum = 0
(1...4).each do |n|
  exc_sum += n
end
raise "Expected (1...4).each sum == 6, got #{exc_sum}" if exc_sum != 6

# 3. each_with_index
weighted = 0
[10, 20, 30].each_with_index do |val, idx|
  weighted += val * idx
end
raise "Expected weighted == 80, got #{weighted}" if weighted != 80

# 4. Process.pid & $$
pid1 = Process.pid
pid2 = $$
raise "Expected positive Process.pid" if pid1 <= 0
raise "Expected Process.pid == $$, got #{pid1} vs #{pid2}" if pid1 != pid2

puts "test_loops_process OK"
