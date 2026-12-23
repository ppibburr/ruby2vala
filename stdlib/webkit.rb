# @namespace Ruby
require_relative 'file'
require_relative 'fileutils'

package "webkit2gtk-4.1"

class WebSiteDataManager < WebKit::WebsiteDataManager
  # @type [WebSiteDataManager?]
  @@_default = nil

  # @return [WebSiteDataManager]
  def self.get_default
    @@_default = WebSiteDataManager.new if @@_default == nil
    return @@_default
  end

  def initialize
    cookie_jar_path = File.expand_path("~/.config/my_ruby_app/cookies.txt")

    FileUtils.mkdir_p(File.dirname(cookie_jar_path))
    FileUtils.mkdir_p(File.expand_path("~/.config/myapp/webkit/base"))
    FileUtils.mkdir_p(File.expand_path("~/.config/myapp/webkit/localstorage"))
    FileUtils.mkdir_p(File.expand_path("~/.config/myapp/webkit/indexddb"))

    Object(
      base_data_directory: File.expand_path("~/.config/myapp/webkit/base"),
      local_storage_directory: File.expand_path("~/.config/myapp/webkit/localstorage"),
      indexeddb_directory: File.expand_path("~/.config/myapp/webkit/indexeddb")
    )

    cookie_manager.accept_policy = :always
    cookie_manager.set_persistent_storage(cookie_jar_path, WebKit::CookiePersistentStorage::TEXT)
  end
end

class WebContext < WebKit::WebContext
  # @type [WebContext?]
  @@_default = nil

  # @return [WebContext]
  def self.get_default
    @@_default = WebContext.new if @@_default == nil
    return @@_default
  end

  def initialize
    Object(website_data_manager: WebSiteDataManager.get_default)
  end
end

class WebSettings < WebKit::Settings
  # @type [WebSettings?]
  @@_default = nil

  # @return [WebSettings]
  def self.get_default
    @@_default = WebSettings.new if @@_default == nil
    return @@_default
  end
  
  def initialize    
    self.enable_developer_extras = true 

    # 1. Essential: Explicitly enable HTML5 Local Storage & Databases
    self.enable_html5_local_storage = true
    self.enable_html5_database = true

    # 2. Crucial for Facebook: Enable cross-origin feature scripting & plugins
    self.enable_javascript = true
    self.javascript_can_open_windows_automatically = true

    # 3. Allow flexible frame interactions (Facebook uses hidden iframe handshakes)
    self.enable_frame_flattening = true
    
    self.hardware_acceleration_policy = :never
    # (Or try ::NEVER if the window is entirely blank due to GPU driver mismatches)
    self.enable_offline_web_application_cache=true

    #// Turn off smooth scrolling (saves CPU and associated animation rendering memory)
    self.enable_smooth_scrolling = false;

    #// If your application doesn't strictly need them, disable plugins and WebGL
    self.enable_plugins = false;
    self.enable_webgl   = false;

    self.user_agent = "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36"
  end
end


class Webview < WebKit::WebView
  def initialize(uri = "http://google.com")
    Object(web_context: WebContext.default, settings: WebSettings.get_default)

    method(:notify)["uri"].connect { uri_changed(uri) }

    puts web_context.website_data_manager.base_data_directory

    load_uri uri
  end
  
  # @signal
  # @param str [String]
  def uri_changed str
    puts "URI: #{str}"
  end
  
  ## override to read/write
  # @type [WebKit.Settings]
  attr_accessor :settings
  
  # @signal
  def load_finished
    print("Ready\n");
    puts "UA: #{user_agent}"
  end
  
  def load_changed e
    if (e == :finished)
      load_finished
    end
  end
  
  def user_agent
    settings.user_agent
  end
  
  # @param ua_str [String]
  def user_agent= ua_str
    settings.user_agent = ua_str
  end 
end

class WebWidget < Gtk::Box
  attr_reader :webview
  def initialize uri="http://google.com"
    
    Object(orientation: Gtk::Orientation::VERTICAL);
    
    @webview  = Ruby::Webview.new(uri)
    @_top     = Gtk::Box.new Gtk::Orientation::HORIZONTAL, 0
    @_bottom  = Gtk::Box.new Gtk::Orientation::HORIZONTAL, 0
    @_sw      = Gtk::ScrolledWindow.new nil,nil
    
    @_sw.add @webview
    
    @webview.method(:uri_changed).connect do
      uri_changed
    end
    
    pack_start @_top, false,true, 0
    pack_start @_sw, true, true, 0
    pack_start @_bottom, false,true, 0
  end
  
  # @return [String]
  def uri
    return @webview.uri
  end
  
  # @signal
  def uri_changed
  
  end
  
  # @param str [String]
  def load_uri str
    @webview.load_uri str
  end
  
  # @param widget [Gtk.Widget]
  # @param expand [Bool]
  # @param fill [Bool]
  # @param padding [CUInt]
  def pack_top widget, expand, fill, padding
    @_top.pack_start widget, expand,fill,padding
  end

  # @param widget [Gtk.Widget]
  # @param expand [Bool]
  # @param fill [Bool]
  # @param padding [CUInt]
  def pack_bottom widget, expand, fill, padding
    @_bottom.pack_start widget, expand,fill,padding
  end
end

class WebWindow < Gtk::Window
  attr_reader :view
  attr_reader :widget
  
  def initialize uri="http://google.com"
    set_default_size 800,600
  
    @widget = Ruby::WebWidget.new uri 
    
    @view = @widget.webview
    
    add @widget
    
    @address = Gtk::Entry.new
    @address.method(:activate).connect do
      addr = @address.text
      addr = "http://#{addr}" unless addr =~ /^[a-zA-Z]+\:/
      
      @widget.load_uri addr
    end
    
    @widget.method(:uri_changed).connect do
      @address.text = @widget.uri # <-- does not emit
      
      @address.set_position -1
    end
    
    @widget.pack_top @address, true,true,0
  end
  
  def delete_event e
    Gtk.main_quit
    false
  end
end

__END__
