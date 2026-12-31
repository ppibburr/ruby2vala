# @namespace RubyRuntime

# @namespace RubyRuntime
# @delegate OptionCallback
# @param val [String]
# @return [void]
def option_callback(val); end

# @namespace RubyRuntime
# @delegate OptionBuilder
# @param opts [OptionParser]
# @return [void]
def option_builder(opts); end

# @namespace RubyRuntime
class OptionSpec
  # @type [String?]
  attr_accessor :short_flag
  # @type [String?]
  attr_accessor :long_flag
  # @type [Bool]
  attr_accessor :takes_arg
  # @type [Bool]
  attr_accessor :optional_arg
  # @type [String]
  attr_accessor :summary
  # @type [String]
  attr_accessor :desc
  # @type [OptionCallback?]
  attr_accessor :callback

  # @param short_flag [String?]
  # @param long_flag [String?]
  # @param takes_arg [Bool]
  # @param optional_arg [Bool]
  # @param summary [String]
  # @param desc [String]
  # @param callback [OptionCallback?]
  def initialize(short_flag, long_flag, takes_arg, optional_arg, summary, desc, callback)
    @short_flag = short_flag
    @long_flag = long_flag
    @takes_arg = takes_arg
    @optional_arg = optional_arg
    @summary = summary
    @desc = desc
    @callback = callback
  end
end

# @namespace RubyRuntime
class OptionParser
  # @type [String]
  attr_accessor :banner

  # @param &block [OptionBuilder?]
  def initialize(&block)
    @banner = "Usage: #{$0} [options]"
    # @type [Array<OptionSpec>]
    @specs = []
    # @type [Array<String>]
    @separators = []

    on("-h", "--help", "Show this help message") do |_v|
      puts to_s
      Process.exit(0)
    end

    yield(self) if block != nil
  end

  # @param text [String]
  # @return [void]
  def separator(text)
    @separators << text
  end

  # Define an option:
  #   opts.on("-o", "--output FILE", "Output path") { |v| ... }
  #   opts.on("-v", "--verbose", "Verbose mode")   { ... }
  #   opts.on("--port PORT", "Port number")        { |v| ... }
  #   opts.on("-f", "Force")                       { ... }
  #
  # @param *args [Array<String>]
  # @param &block [OptionCallback?]
  # @return [OptionParser]
  def on(*args, &block)
    #args = [shortn,longn, d]
    # @type [String?]
    short_f = nil
    # @type [String?]
    long_f = nil
    takes_arg = false
    optional_arg = false
    desc = ""
    # @type [Array<String>]
    labels = []

    args.each do |raw|
      part = raw.strip
      if part.start_with?("--")
        labels << part
        space_idx = part.index(" ")
        eq_idx = part.index("=")
        # @type [Integer]
        cut = -1
        if space_idx !=nil && eq_idx !=nil
          cut = space_idx < eq_idx ? space_idx : eq_idx
        elsif space_idx !=nil
          cut = space_idx
        elsif eq_idx !=nil
          cut = eq_idx
        end

        if cut != -1
          long_f = part[0...cut]
          takes_arg = true
          optional_arg = part.include?("[")
        else
          long_f = part
        end
      elsif part.start_with?("-") && part.length >= 2
        labels << part
        short_f = part[0..1]
        if part.length > 2
          takes_arg = true
          optional_arg = part.include?("[")
        end
      else
        desc = part
      end
    end

    summary = labels.join(", ")
    @specs << OptionSpec.new(short_f, long_f, takes_arg, optional_arg, summary, desc, block)
    return self
  end

  # @return [String]
  def to_s
    # @type [Array<String>]
    lines = [@banner]
    @specs.each do |spec|
      padded = spec.summary
      while padded.length < 28
        padded = "#{padded} "
      end
      lines << "    #{padded} #{spec.desc}"
    end
    return lines.join("\n")
  end

  # Parse an array of arguments and return remaining positional arguments.
  #
  # @param argv [Array<String>]
  # @return [Array<String>]
  def parse(argv)
    # @type [Array<String>]
    rest = []
    i = 0
    stop_parsing = false

    while i < argv.length
      arg = argv[i]

      if stop_parsing
        rest << arg
        i += 1
        next
      end

      if arg == "--"
        stop_parsing = true
        i += 1
        next
      end

      if arg.start_with?("--") && arg.length > 2
        # @type [String]
        flag_name = arg
        # @type [String?]
        inline_val = nil
        eq_idx = arg.index("=")
        if eq_idx !=nil
          flag_name = arg[0...eq_idx]
          inline_val = arg[(eq_idx + 1)..-1]
        end

        spec = find_long(flag_name)
        if spec == nil
          raise "invalid option: #{flag_name}"
        end

        if spec.takes_arg
          if inline_val != nil
            spec.method(:callback).call(inline_val) if spec.callback != nil
          elsif (i + 1) < argv.length && !argv[i + 1].start_with?("-")
            i += 1
            spec.method(:callback).call(argv[i]) if spec.callback != nil
          elsif spec.optional_arg
            spec.method(:callback).call("") if spec.callback != nil
          else
            raise "missing argument: #{flag_name}"
          end
        else
          spec.method(:callback).call("true") if spec.callback != nil
        end
        i += 1
      elsif arg.start_with?("-") && arg.length >= 2
        # Short option or cluster (e.g., `-v`, `-vf`, `-o foo`, `-ofoo`)
        # @type [Integer]
        pos = 1
        while pos < arg.length
          ch = arg[pos..pos]
          flag_name = "-#{ch}"
          spec = find_short(flag_name)
          if spec == nil
            raise "invalid option: #{flag_name}"
          end

          if spec.takes_arg
            if (pos + 1) < arg.length
              val = arg[(pos + 1)..-1]
              spec.method(:callback).call(val) if spec.callback != nil
              pos = arg.length
            elsif (i + 1) < argv.length && !argv[i + 1].start_with?("-")
              i += 1
              spec.method(:callback).call(argv[i]) if spec.callback != nil
              pos = arg.length
            elsif spec.optional_arg
              spec.method(:callback).call("") if spec.callback != nil
              pos = arg.length
            else
              raise "missing argument: #{flag_name}"
            end
          else
            spec.method(:callback).call("true") if spec.callback != nil
            pos += 1
          end
        end
        i += 1
      else
        rest << arg
        i += 1
      end
    end

    return rest
  end

  # Parse and mutate `ARGV` (`RubyRuntime._argv_`) in-place, returning remaining positional args.
  #
  # @param argv [Array<String>?]
  # @return [Array<String>]
  def parse!(argv = nil)
    # @type [Array<String>]
    input = []
    if argv != nil
      argv.each { |a| input << a }
    else
      ARGV.each { |a| input << a }
    end

    rest = parse(input)

    if argv != nil
      argv.clear
      rest.each { |r| argv << r }
    end
    RubyRuntime._argv_ = RubyRuntime.to_strv(rest)
    return rest
  end

  # @param name [String]
  # @return [OptionSpec?]
  # private 
  def find_long(name)
    @specs.each do |s|
      return s if s.long_flag == name
    end
    return nil
  end

  # @param name [String]
  # @return [OptionSpec?]
  # private 
  def find_short(name)
    @specs.each do |s|
      return s if s.short_flag == name
    end
    return nil
  end
end
