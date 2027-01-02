# @namespace Ruby::Open3

package "gio-2.0"
require "io"

  # @namespace Ruby::Open3
  class WaitThread < RubyFullObject
    # @param sub [GLib.Subprocess]
    def initialize(sub)
      @sub = sub
      @waited = false
      @status = 0
      id_str = sub.get_identifier
      @pid = id_str != nil ? id_str.to_i : 0
    end

    # @return [Integer]
    def pid
      return @pid
    end

    # @return [Integer]
    def value
      if !@waited
        @waited = true
        @sub.wait
        @status = Int64 >> @sub.get_exit_status
        RubyRuntime.last_status = @status
      end
      return @status
    end
  end
  # @namespace Ruby::Open3
  class Popen3Result < RubyFullObject
    attr_reader :stdin
    attr_reader :stdout
    attr_reader :stderr
    attr_reader :wait_thr

    # @param stdin_io [Ruby::IO]
    # @param stdout_io [Ruby::IO]
    # @param stderr_io [Ruby::IO]
    # @param wait_thr [Ruby::Open3::WaitThread]
    def initialize(stdin_io, stdout_io, stderr_io, wait_thr)
      @stdin = stdin_io
      @stdout = stdout_io
      @stderr = stderr_io
      @wait_thr = wait_thr
    end
  end

  # @namespace Ruby::Open3
  # @param cmd [String]
  # @yield [Ruby::IO, Ruby::IO, Ruby::IO, Ruby::Open3::WaitThread]
  # @return [Ruby::Open3::Popen3Result]
  def popen3(cmd)
    flags = GLib::SubprocessFlags::STDIN_PIPE | GLib::SubprocessFlags::STDOUT_PIPE | GLib::SubprocessFlags::STDERR_PIPE
    sub = GLib::Subprocess.new(flags, "/bin/sh", "-c", cmd)
    stdin_io = Ruby::IO.new(nil, sub.get_stdin_pipe)
    stdout_io = Ruby::IO.new(sub.get_stdout_pipe, nil)
    stderr_io = Ruby::IO.new(sub.get_stderr_pipe, nil)
    wait_thr = WaitThread.new(sub)

    if block_given?
      begin
        yield(stdin_io, stdout_io, stderr_io, wait_thr)
      ensure
        stdin_io.close
        stdout_io.close
        stderr_io.close
        wait_thr.value
      end
    end

    return Popen3Result.new(stdin_io, stdout_io, stderr_io, wait_thr)
  end


