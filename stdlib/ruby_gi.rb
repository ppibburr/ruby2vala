require "gobject-introspection"

module RubyGI
  class Loader < GObjectIntrospection::Loader
    def self.load_lib(namespace, target_mod = nil, version = "0.1")
      mod = target_mod || resolve_target_module(namespace)
      loader = new(mod)
      loader.load(namespace)#, version: version)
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
