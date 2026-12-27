# 1. `# @async`, `defer`, `.begin`, and `.callback` with GLib.MainLoop
@async_log = [] # error: This access invalid outside of instance methods. toplevel main! maybe wrap in public class RubyRuntime.Main {public static T main(...)} ?

# @async
# @param loop [GLib::MainLoop]
def async_step_two(loop)
  GLib::Idle.add(method(:async_step_two).callback)
  defer
  @async_log << "step_two"
  loop.quit
end

# @async
# @param loop [GLib::MainLoop]
def async_step_one(loop)
  @async_log << "step_one"
  defer async_step_two(loop)
end

# 2. `await` continuation-passing transform in non-async method
# @param loop [GLib::MainLoop]
def run_with_await(loop)
  @async_log << "before_await"
  await async_step_one(loop)
  @async_log << "after_await"
end

loop = GLib::MainLoop.new
run_with_await(loop)
@async_log << "loop_start"
loop.run

raise "Unexpected async order: #{@async_log.join(',')}" if @async_log.join(",") != "before_await,step_one,loop_start,step_two,after_await"

# 3. `RubyRuntime.Generator<G>` with `defer(val)`, `g.resume`, and `for i in g`
g = Generator.new do
  (1..4).each do |n|
    defer(n * 10)
  end
end

r1 = g.resume
r2 = g.resume
raise "Expected r1 == 10, got #{r1}" if r1 != 10
raise "Expected r2 == 20, got #{r2}" if r2 != 20

collected = []
for v in g
  collected << v
end
raise "Expected remaining, got #{collected.length}" if collected.length != 2 || collected[0] != 30 || collected[1] != 40
raise "Expected nil after exhaustion" if g.resume != nil

puts "test_async_generators OK"
