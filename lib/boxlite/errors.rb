# frozen_string_literal: true

module BoxLite
  class Error < StandardError
    attr_reader :code, :status, :request_id, :body

    def initialize(message = nil, code: nil, status: nil, request_id: nil, body: nil)
      super(message)
      @code = code
      @status = status
      @request_id = request_id
      @body = body
    end
  end

  class ConnectionError < Error; end
  class AuthenticationError < Error; end
  class NotFoundError < Error; end
  class ConflictError < Error; end
  class TimeoutError < Error; end
  class APIError < Error; end

  class ExecFailed < Error
    attr_reader :result

    def initialize(result)
      @result = result
      super("command exited with status #{result.exit_code}")
    end
  end
end
