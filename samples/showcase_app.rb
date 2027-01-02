require "showcase_lib"

# Notice: zero explicit type annotations needed here — all parameter, return,
# operator, and block types flow automatically from `showcase_lib.rbs` + `.vapi`!

pipe = Showcase::Pipeline.new("ruby2vala-showcase")

m1 = Showcase::Metric.new("compile_ms", 18)
m2 = Showcase::Metric.new("link_ms", 24)
combined = m1 + m2

pipe.add(m1)
pipe.add(m2)
pipe.add(combined)

puts "Pipeline: #{pipe.title} (#{pipe.count} metrics)"
puts "First: #{pipe[0].summary}, Combined: #{pipe[2].summary}"
puts "Comparison m1 < m2: #{m1 < m2}"

# Capture subprocess lines using Open3.popen3 + inline `while line = stdout.gets`
lines = pipe.capture_lines("printf 'alpha\nbeta\ngamma\n'")
puts "Captured #{lines.length} lines: #{lines.join(", ")}"

# Generator + `for .. in`
fib = Generator.new do
  a = 0
  b = 1
  5.times do
    defer a
    nxt = a + b
    a = b
    b = nxt
  end
end

fib_nums = []
for n in fib
  fib_nums << n.to_s
end
puts "Fibonacci(5): #{fib_nums.join(", ")}"

# Async/await on GLib.MainLoop
def async_step(loop)
  GLib::Idle.add method(:async_step).callback
  defer
  puts "Async step completed on GLib.MainLoop!"
  loop.quit
end

def run_async(loop)
  await async_step(loop)
end

loop = GLib::MainLoop.new
run_async(loop)
loop.run

puts "JSON output: #{pipe.to_json}"
