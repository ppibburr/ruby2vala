require "gobject-introspection"
require "fiddle"

module RubyGI
  def self.coerce_gee_item(list, val)
    return val unless val.is_a?(Integer) && val != 0
    et = list.respond_to?(:element_type) ? list.element_type : nil
    if et
      case et.name
      when "gchararray"
        return Fiddle::Pointer.new(val).to_s.force_encoding("UTF-8")
      when "gint", "glong", "gint64", "guint", "gulong", "guint64", "gboolean"
        return val
      end
      if et.type_is_a?(GLib::Type::OBJECT) || et.type_is_a?(GLib::Type::INTERFACE)
        return GObjectIntrospection::Loader.instantiate_gobject_pointer(val)
      end
    end
    Fiddle::Pointer.new(val).to_s.force_encoding("UTF-8")
  end

  module GeeListExt
    include Enumerable

    def each
      return enum_for(:each) unless block_given?
      i = 0
      n = size
      while i < n
        yield RubyGI.coerce_gee_item(self, get(i))
        i += 1
      end
      self
    end

    def [](idx)
      RubyGI.coerce_gee_item(self, get(idx))
    end

    def length
      size
    end
  end

  module GeeMapExt
    include Enumerable

    def [](k)
      RubyGI.coerce_gee_item(self, get(k))
    end

    def []=(k, v)
      set(k, v)
    end

    def each
      return enum_for(:each) unless block_given?
      entries.each do |entry|
        yield entry.key, RubyGI.coerce_gee_item(self, entry.value)
      end
      self
    end

    def length
      size
    end
  end

  def self.patch_gee!
    if !Object.const_defined?("Gee")
      gee_mod = Object.const_set("Gee", Module.new)
      Loader.new(gee_mod).load("Gee")
    end

    [Gee::ArrayList, Gee::LinkedList, Gee::List].each do |klass|
      next unless klass.is_a?(Class) || klass.is_a?(Module)
      klass.include(GeeListExt) unless klass < GeeListExt
    end

    if defined?(Gee::HashMap)
      Gee::HashMap.include(GeeMapExt) unless Gee::HashMap < GeeMapExt
    end
  end

  class Loader < GObjectIntrospection::Loader
    def self.load_lib(namespace, target_mod = nil, version = "0.1")
      RubyGI.patch_gee!
      mod = target_mod || resolve_target_module(namespace)
      loader = new(mod)
      loader.load(namespace)
      mod
    end

    def self.resolve_target_module(namespace)
      if Object.const_defined?(namespace, false)
        Object.const_get(namespace)
      else
        Object.const_set(namespace, Module.new)
      end
    end
  end

  def self.bind(*namespaces, version: "0.1", into: nil)
    namespaces.flatten.map do |ns|
      Loader.load_lib(ns.to_s, into, version)
    end
  end
end
