scores = { "alice" => 10, "bob" => 20 }
scores["carol"] = 30

raise "Expected scores['alice'] == 10" if scores["alice"] != 10
raise "Expected scores.key?('bob')" if !scores.key?("bob")
raise "Expected !scores.key?('dave')" if scores.key?("dave")
raise "Expected scores.keys.length == 3" if scores.keys.length != 3
raise "Expected scores.values.length == 3" if scores.values.length != 3

total = 0
scores.each do |_k, v|
  total += v
end
raise "Expected total == 60, got #{total}" if total != 60

scores.delete("bob")
raise "Expected !scores.key?('bob') after delete" if scores.key?("bob")

puts "test_hashes OK"
