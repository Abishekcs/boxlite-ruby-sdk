# frozen_string_literal: true

require "json"

require_relative "errors"
require_relative "exec_result"

module BoxLite
  # A handle to one box. Instances are cheap and hold no socket, so a handle
  # may be passed between fibers; each call opens its own connection.
  class Box
    CHANNEL_STDOUT = 0x01
    CHANNEL_STDERR = 0x02

    attr_reader :client, :data

    def initialize(client, data)
      @client = client
      @data = data || {}
    end

    def id
      @data["box_id"]
    end
    alias box_id id

    def name
      @data["name"]
    end

    def status
      @data["status"]
    end

    def image
      @data["image"]
    end

    def cpus
      @data["cpus"]
    end

    def memory_mib
      @data["memory_mib"]
    end

    def created_at
      @data["created_at"]
    end

    def updated_at
      @data["updated_at"]
    end

    def auto_stop
      @data["auto_stop"]
    end

    def auto_delete
      @data["auto_delete"]
    end

    def running?
      status == "running"
    end

    def refresh
      @data = client.get_box(id).data
      self
    end

    def start
      @data = client.start_box(id).data
      self
    end

    def stop
      @data = client.stop_box(id).data
      self
    end

    def remove(force: false)
      client.remove_box(id, force: force)
      @removed = true
      nil
    end
    alias close remove

    def removed?
      @removed == true
    end

    # Runs a command and returns an ExecResult. A non-zero exit is a result,
    # not an exception; use #exec! when it should raise.
    def exec(*argv, env: nil, working_dir: nil, timeout: nil, tty: false, user: nil, stdin: nil)
      run(argv, env: env, working_dir: working_dir, timeout: timeout, tty: tty, user: user,
                stdin: stdin, stream: nil)
    end

    # Like #exec, but raises ExecFailed on a non-zero exit.
    def exec!(*argv, **)
      result = exec(*argv, **)
      raise ExecFailed, result unless result.success?

      result
    end

    # Yields each output chunk in arrival order and returns an ExecResult that
    # carries the exit code. Output is not accumulated.
    def exec_stream(*argv, env: nil, working_dir: nil, timeout: nil, tty: false, user: nil,
                    stdin: nil, &block)
      unless block
        return enum_for(:exec_stream, *argv, env: env, working_dir: working_dir, timeout: timeout,
                                             tty: tty, user: user, stdin: stdin)
      end

      run(argv, env: env, working_dir: working_dir, timeout: timeout, tty: tty, user: user,
                stdin: stdin, stream: block)
    end

    def inspect
      "#<#{self.class} id=#{id.inspect} status=#{status.inspect} image=#{image.inspect}>"
    end

    private

    def run(argv, env:, working_dir:, timeout:, tty:, user:, stdin:, stream:)
      command, *args = normalize_argv(argv)
      body = { "command" => command }
      body["args"] = args unless args.empty?
      body["env"] = env if env && !env.empty?
      body["working_dir"] = working_dir if working_dir
      body["timeout_seconds"] = timeout if timeout
      body["tty"] = true if tty
      body["user"] = user if user

      response = client.start_execution(id, body)
      execution_id = response.is_a?(Hash) ? response["execution_id"] : nil
      raise APIError, "exec response did not include an execution_id" unless execution_id

      collect(execution_id, stdin: stdin, timeout: timeout, stream: stream)
    end

    def normalize_argv(argv)
      argv = argv.first if argv.size == 1 && argv.first.is_a?(Array)
      argv = Array(argv).map(&:to_s)
      raise ArgumentError, "exec requires a command" if argv.empty?

      argv
    end

    def collect(execution_id, stdin:, timeout:, stream:)
      stdout = +"".b
      stderr = +"".b
      exit_code = nil
      socket = nil

      begin
        socket = client.open_websocket(
          client.box_path(id, "executions", execution_id, "attach"),
          query: { "stdin" => stdin ? "1" : "0" },
          read_timeout: timeout ? timeout + 5 : nil
        )

        if stdin
          socket.write_binary(stdin.to_s)
          socket.write_text(JSON.generate({ "type" => "stdin_eof" }))
        end

        socket.each_event do |event|
          case event[0]
          when :message
            code = handle_message(event[1], stdout, stderr, stream)
            exit_code = code unless code.nil?
          when :error
            raise ConnectionError, event[1]
          when :close
            break
          end
        end
      rescue TimeoutError => e
        if timeout
          begin
            client.kill_execution(id, execution_id)
          rescue StandardError
            nil
          end
          raise TimeoutError, "execution timed out after #{timeout}s"
        end

        raise ConnectionError, e.message
      ensure
        socket&.close
      end

      exit_code = fallback_exit_code(execution_id) if exit_code.nil?
      ExecResult.new(stdout: stdout, stderr: stderr, exit_code: exit_code)
    end

    def handle_message(data, stdout, stderr, stream)
      if data.encoding == Encoding::BINARY
        handle_binary(data, stdout, stderr, stream)
        nil
      else
        handle_text(data)
      end
    end

    def handle_binary(data, stdout, stderr, stream)
      return if data.empty?

      channel = data.getbyte(0)
      payload = data.byteslice(1, data.bytesize - 1)
      case channel
      when CHANNEL_STDOUT
        stdout << payload
        stream&.call(Chunk.new(stream: :stdout, data: payload))
      when CHANNEL_STDERR
        stderr << payload
        stream&.call(Chunk.new(stream: :stderr, data: payload))
      end
    end

    def handle_text(data)
      message = JSON.parse(data)
      return unless message.is_a?(Hash)

      case message["type"]
      when "exit"
        message["exit_code"]
      when "error"
        raise APIError.new(message["message"] || "execution error", code: "execution_error")
      end
    rescue JSON::ParserError
      nil
    end

    def fallback_exit_code(execution_id)
      info = client.execution(id, execution_id)
      raise ConnectionError, "execution status unavailable" unless info.is_a?(Hash)

      return info["exit_code"] unless info["exit_code"].nil?

      case info["status"]
      when "timed_out" then raise TimeoutError, "execution timed out"
      when "killed" then 137
      else raise ConnectionError, "execution stream closed before the process exited"
      end
    end
  end
end
