require_relative "../stdlib/webkit"

Gtk.init ARGV
WebWindow.new.show_all
Gtk.main
