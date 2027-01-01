# 1. Destructured block parameters on Hash (`each_pair { |(k, v)| ... }`)
scores = { "alice" => 10, "bob" => 25 }
total = 0
names = ""
scores.each_pair do |(k, v)|
  total = total + (Integer >> v) # still required, but is good ?
  names = names + k
end
raise "each_pair destructuring failed" unless total == 35 && names.include?("alice") && names.include?("bob")

# 2. Blockless Hash#each => Enumerator<Gee.Map.Entry<K, V>>
idx_sum = 0
val_sum = 0
scores.each.with_index do |entry, i|
  idx_sum += i
  val_sum += entry.value
end

raise "hash.each.with_index failed" unless idx_sum == 1 && val_sum == 35

mapped = scores.each.map { |entry|
 "#{entry.key}=#{entry.value}" 
}

raise "hash.each.map failed" unless mapped.length == 2 && (mapped.include?("alice=10") || mapped.include?("bob=25"))

# 3. Destructured block parameters on nested Array (`pairs.each { |(a, b)| ... }`)
pairs = [[10, 20], [30, 40]]
pair_sum = 0
pairs.each do |(a, b)|
  pair_sum += (a + b)
end
raise "nested array destructuring failed" unless pair_sum == 100

# 4. Runtime RbValue tuple unboxing helpers (`to_list`, `to_string_map`, `to_string_list`)
raw_tuple = [201, { "Content-Type" => "application/json" }, ["ok", "!"]]
# @type [Dynamic]
dyn_tuple = raw_tuple
# @type [Array<Dynamic>]
parts = dyn_tuple.to_list
# @type [Hash<String, String>]
hdrs = parts[1].to_string_map
# @type [Array<String>]
chunks = parts[2].to_string_list
raise "RbValue tuple helpers failed" unless parts.length == 3 && parts[0].to_i == 201 && hdrs["Content-Type"] == "application/json" && chunks.join == "ok!"

puts "Hash blockless .each, destructured blocks, and RbValue tuple helpers passed!"
