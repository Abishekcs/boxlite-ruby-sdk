# frozen_string_literal: true

require "json"
require "net/http"
require "uri"

require_relative "paths"

module BoxLite
  class HTTP
    RETRYABLE = [Errno::ECONNRESET, Errno::EPIPE, EOFError, IOError].freeze

    def initialize(configuration)
      @configuration = configuration
    end

    def get(path, query: nil, auth: true)
      request(Net::HTTP::Get, path, query: query, auth: auth)
    end

    def post(path, body: nil, query: nil, auth: true, idempotency_key: nil)
      request(Net::HTTP::Post, path, query: query, body: body, auth: auth,
                                     idempotency_key: idempotency_key)
    end

    def put(path, body: nil, query: nil, auth: true)
      request(Net::HTTP::Put, path, query: query, body: body, auth: auth)
    end

    def delete(path, query: nil, auth: true)
      request(Net::HTTP::Delete, path, query: query, auth: auth)
    end

    private

    def request(klass, path, query: nil, body: nil, auth: true, idempotency_key: nil)
      uri = build_uri(path, query)
      request = klass.new(uri)
      request["Accept"] = "application/json"
      request["Authorization"] = "Bearer #{@configuration.api_key}" if auth && @configuration.api_key
      request["Idempotency-Key"] = idempotency_key if idempotency_key

      if body
        request["Content-Type"] = "application/json"
        request.body = JSON.generate(body)
      end

      handle(perform(uri, request))
    end

    def perform(uri, request)
      attempts = 0

      begin
        Net::HTTP.start(
          uri.host,
          uri.port,
          use_ssl: uri.scheme == "https",
          open_timeout: @configuration.open_timeout,
          read_timeout: @configuration.read_timeout,
          write_timeout: @configuration.write_timeout
        ) { |http| http.request(request) }
      rescue *RETRYABLE => e
        raise ConnectionError, e.message unless retryable?(request) && attempts < @configuration.max_retries

        attempts += 1
        sleep(0.1 * attempts)
        retry
      rescue Net::OpenTimeout, Net::ReadTimeout, Net::WriteTimeout => e
        raise TimeoutError, e.message
      rescue SocketError, SystemCallError => e
        raise ConnectionError, e.message
      end
    end

    def retryable?(request)
      request.is_a?(Net::HTTP::Get) || request.is_a?(Net::HTTP::Head)
    end

    def build_uri(path, query)
      base = @configuration.base_uri
      uri = base.dup
      uri.path = Paths.join(base.path, path)
      uri.query = URI.encode_www_form(query) if query && !query.empty?
      uri
    end

    def handle(response)
      status = response.code.to_i
      return parse_body(response) if status.between?(200, 299)

      raise_error(response, status)
    end

    def parse_body(response)
      body = response.body
      return nil if body.nil? || body.empty?

      json = response["content-type"].to_s.include?("json") || body.start_with?("{", "[")
      return body unless json

      JSON.parse(body)
    rescue JSON::ParserError
      body
    end

    def raise_error(response, status)
      payload = error_payload(response)
      error_class =
        case status
        when 401, 403 then AuthenticationError
        when 404 then NotFoundError
        when 409 then ConflictError
        when 408, 504 then TimeoutError
        else APIError
        end

      raise error_class.new(
        payload["message"] || response.message,
        code: payload["code"],
        status: status,
        request_id: payload["request_id"] || response["x-request-id"],
        body: payload
      )
    end

    def error_payload(response)
      data = JSON.parse(response.body.to_s)
      return { "message" => response.body.to_s[0, 200] } unless data.is_a?(Hash)

      error = data["error"]
      if error.is_a?(Hash)
        { "code" => error["code"], "message" => error["message"], "request_id" => error["request_id"] }
      else
        {
          "code" => data["code"],
          "message" => data["message"] || (error if error.is_a?(String)),
          "request_id" => data["request_id"]
        }
      end
    rescue JSON::ParserError
      { "message" => response.body.to_s[0, 200] }
    end
  end
end
