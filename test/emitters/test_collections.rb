nums = [10, 20, 30]
nums << 40
raise "Expected nums[-1] == 40" if nums[-1] != 40
nums[-1] = 3
raise "Expected nums.length == 4" if nums.length != 4
raise "Expected nums[0] == 10" if nums[0] != 10
raise "Expected nums[-2] == 30" if nums[-2] != 30
raise "Expected nums[-1] == 3" if nums[-1] != 3
raise "Expected nums.include?(20)" if !nums.include?(20)

idx = nums.index(30)
raise "Expected nums.index(30) == 2" if idx != 2
raise "Expected nums.index(99) == nil" if nums.index(99) != nil

doubled = nums.map { |n| n * 2 }
raise "Expected doubled[1] == 40" if doubled[1] != 40

big = nums.select { |n| n >= 25 }

raise "Expected big.length == 2" if big.length != 1

found = nums.find { |n| n > 15 }
raise "Expected found == 20" if found != 20

words = ["a", "b", "c"]
raise "Expected words.join('-') == 'a-b-c'" if words.join("-") != "a-b-c"

puts "test_collections OK"
