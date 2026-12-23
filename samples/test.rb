
package "json-glib-1.0"
package "gtk+-3.0"

def splat *o
  p o[1]
end

def splat1 a,*o
  p a==o[0]
end

def splat2
  splat 0,1,2
  splat1 0,0,1,2,3
  a=[1,2]
  splat *a
  splat1 1,*a
  splat "1",1
  b = [1,*a]
end

splat2

def quux moof: 1, bar: 5
  p moof==bar
end

def greet(name:, greeting: "Hello", **extra)
 print greeting
 puts name
 #p extra
 
 # *oof* ruby hash#each yields [key1,val1]
 extra.each { |e|
   puts "#{e.value}" # but value works!
 }
 
  extra.each_pair { |k,v|
   puts "#{k}: #{v}"
 }
 
 
   ## *oof* .keys got () appended
   for k in extra.keys
     puts "#{k}: #{extra[k]}"
  end

  ## suppose could pass extra as v to mirror ruby ?
  # for v in extra
  #   puts "#{v['other']}"
  # end
end

# greet # compile error, good

greet name: 'friend', other: 'another'

quux
quux moof: 5
quux not_declared: 0 # suppose okay ?

# @delegate
# @param line [String]
# @return [Boolean]
def line_handler(line); end

# ...

module Foo
  def do_foo a
    p a
    
    return true
  end
end

def ne_br
  a = [1,2,3,4]
  a.map do |q|
    next q if q == 1
    
    q+1
  end
end

# @method _generic
# @return [Array<String>]
<<~VALA
public Gee.ArrayList<string> _generic() {
  var a = new Gee.ArrayList<string>();
  a.add("foo");
  return a;
}
VALA

class Window < Gtk::Window
  include Foo
  
  # ...
  # @signal
  # @param msg [String]
  def status_changed(msg); 
    puts "status: #{msg}\n"
  end


  # @override
  def delete_event e
    # fall through to 'destroy'
    false
  end
  
  # as expected! :)
  def destroy
    Gtk.main_quit
  end
  
  # @return [Gtk.CheckButton]
  # @param widget [Gtk.Widget]
  def to_cb widget
    return widget
  end
  
  def mod_h h
    h[:assumed_boxed] = "also boxed"
  end
  
  def to_h
    h = {}
    h1 = {foo: true}
    h2 = {bar: 1, quux: "foo"}
    p h1[:foo]
    p h2[:bar]
    mod_h h2
    
    @popover_box.get_children.each do |c|
      cb = to_cb(c)
      h[cb.label] = cb.active ? "true" : "false"
      h.set(cb.label, cb.active ? "true" : "false")
      h2['other'] = "gets boxed"
    end 
    return h
  end
  
  # TODO: .to_json autmatically depends on glib package
  #  -- any value that is or with a to_<valid json type> should be this simple: foo.to_json (provided not concrete declared)
  def to_json
    "{}" # TODO: to_h.to_json
  end

  # TODO: $0 should resolve inside!
  # TODO: ARGV should resolve inside!
  def initialize dollar_0=$0, argv=ARGV
    super title: "foo"
    
    self.title = "Hello #{dollar_0}"
    puts title            # -> stdout.printf ("%s\n", this.title);
    
    method(:delete_event).connect {|w,e|
      @us = w
      @m = e;
      puts "bye\n"
      false
    }

    GLib::Idle.add { puts :idle; false}

    status_changed(title) # -> this.status_changed (this.title);
   
    set_default_size 800,600
   
    box = Gtk::Box.new(Gtk::Orientation::VERTICAL, 6);
    box.margin = 12;

    @popover_box = Gtk::Box.new(Gtk::Orientation::VERTICAL, 4);
    popover_box.margin = 8;

    argv.each do |a|
      check = Gtk::CheckButton.new_with_label(a)
      popover_box.pack_start(check, false,false,0);
    end
    
    menu_button = Gtk::MenuButton.new
    popover = Gtk::Popover.new(menu_button);
    popover.add(popover_box);
    popover.set_position(Gtk::PositionType::BOTTOM);
    popover.show_all
    
    menu_button.label = "Options";
    menu_button.set_popover(popover);

    box.add(menu_button);
    add box;
    
    show_all
    
    present
    
    str = "asd"
    if str =~ /(.*?)d/
      p $1
      p $~[0]
      p $~[1]
      p $&
      if "asd"=~/#{"asd"}/
        p Regexp.new("asd").match("asd")
      end
    end
    
    p Process.pid
    p $$
    
    a = [1,2,3]
    for v in a
      p v+1
    end
    
    a.each_with_index do |q,i|
      p "#{i} is: #{q}"
    end
    
    [1,2,3,4].each_with_index do |q,i|
      p q
      p i
    end
    
    5.times do |i|
      p i
    end
    
    for v in 0..3
      p v
    end
    
    for v in [0,1,2]
      p v
    end
    
    for v in (a.map() do |q| q+1 end)
      puts "mapped: #{v}"
    end
    
    b = a.select do |q|
      q > 2
    end
    
    c = b.find_all do |q|
      q > 2
    end
    
    puts c[0]
    puts "find_all[0]: #{c[0]}"

    f = c.find do |q|
      q == 2
    end
    
    if f
      puts "f is: #{f}"
    end
    
    for v in c
      p v
    end
    
    
    p generic[0]
    Gtk.main
  end

  def generic
    return _generic();
  end
end


Gtk.init nil

w = Window.new $0
p w.do_foo(5)
ENV["MY_GREETING"] = "Hello"
user = ENV.fetch("USER", "guest")
puts "#{ENV["MY_GREETING"]}, #{user}!"

files = `ls -1 #{ENV["HOME"]}`.strip.split("\n")
puts "Found #{files.length} items"
