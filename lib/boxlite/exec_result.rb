# frozen_string_literal: true

module BoxLite
  class ExecResult
    attr_reader :stdout, :stderr, :exit_code

    def initialize(stdout: "", stderr: "", exit_code: nil)
      @stdout = stdout
      @stderr = stderr
      @exit_code = exit_code
    end

    def success?
      !exit_code.nil? && exit_code.zero?
    end

    def inspect
      "#<#{self.class} exit_code=#{exit_code.inspect} stdout=#{stdout.bytesize}B stderr=#{stderr.bytesize}B>"
    end
  end

  Chunk = Struct.new(:stream, :data, keyword_init: true) do
    def stdout?
      stream == :stdout
    end

    def stderr?
      stream == :stderr
    end
  end
end
