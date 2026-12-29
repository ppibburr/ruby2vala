class BaseService
  # @type [String]
  attr_reader :name
  # @type [Integer]
  attr_reader :port
  # @type [String]
  attr_reader :tag

  # @param name [String]
  # @param port [Integer]
  def initialize(name, port = 8080)
    @name = name
    @port = port
    @tag = "default"
  end

  # Named Vala constructor -> `public BaseService.from_url (string url)`
  # @param url [String]
  def self.new_from_url(url)
    @name = url
    @port = 443
    @tag = "url"
  end
end

# Subclass without `initialize` automatically inherits `BaseService` constructors
class ChildService < BaseService
  # @return [String]
  def summary
    return "#{@name}:#{@port}:#{@tag}"
  end
end

# Class with `construct {}` & `self.construct {}` (auto-promoted to `GLib.Object`)
class ConfiguredWidget
  # @type [Integer]
  @@boot_count = 0

  # @type [String]
  attr_accessor :label

  self.construct do
    @@boot_count += 1
  end

  construct do
    @label = "ready" if @label == nil
  end

  # @return [Integer]
  def self.boot_count
    return @@boot_count
  end
end

c1 = ChildService.new("api", 9000)
raise "Expected 'api:9000:default', got '#{c1.summary}'" if c1.summary != "api:9000:default"

c2 = ChildService.new_from_url("https://example.com")
raise "Expected 'https://example.com:443:url', got '#{c2.summary}'" if c2.summary != "https://example.com:443:url"

w = ConfiguredWidget.new
raise "Expected ConfiguredWidget label == 'ready', got '#{w.label}'" if w.label != "ready"
raise "Expected boot_count == 1, got #{ConfiguredWidget.boot_count}" if ConfiguredWidget.boot_count != 1

puts "test_construct_and_ctors OK"
