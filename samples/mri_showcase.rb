RubyGI.bind("Showcase")


pipe = Showcase::Pipeline.new("mri-gi-showcase")

m1 = Showcase::Metric.new("parse_ms", 12)
m2 = Showcase::Metric.new("codegen_ms", 29)
combined = m1._op_add(m2)

pipe.add(m1)
pipe.add(m2)
pipe.add(combined)

puts "MRI Pipeline: #{pipe.title} (#{pipe.count} metrics)"
puts "First: #{pipe.get(0).summary}, Combined: #{pipe.get(2).summary}"
puts "Comparison m1 <=> m2: #{m1._op_cmp(m2)}"

lines = pipe.capture_lines("printf 'one\ntwo\nthree\n'")
#p Showcase.aget(GLib::Type::STRING, lines,0,nil,nil)
puts "Captured from native Open3.popen3 via GI: #{lines.to_a.join(", ")}"

puts "JSON from native Json.Builder via GI: #{pipe.to_json}"
