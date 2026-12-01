# frozen_string_literal: true

require "uri"

module BoxLite
  class Configuration
    DEFAULT_URL = "http://localhost:8100"

    attr_reader :url
    attr_accessor :api_key, :path_prefix, :open_timeout, :read_timeout, :write_timeout, :max_retries

    def initialize(url: nil, api_key: nil, path_prefix: nil, open_timeout: 10, read_timeout: 60,
                   write_timeout: 60, max_retries: 2)
      @url = url || ENV.fetch("BOXLITE_REST_URL", DEFAULT_URL)
      @api_key = api_key.nil? ? ENV.fetch("BOXLITE_API_KEY", nil) : api_key
      @path_prefix = path_prefix
      @open_timeout = open_timeout
      @read_timeout = read_timeout
      @write_timeout = write_timeout
      @max_retries = max_retries
      validate!
    end

    def url=(value)
      @url = value
      validate!
    end

    def base_uri
      URI.parse(url)
    end

    def with(**overrides)
      self.class.new(
        url: overrides.fetch(:url, url),
        api_key: overrides.key?(:api_key) ? overrides[:api_key] : api_key,
        path_prefix: overrides.key?(:path_prefix) ? overrides[:path_prefix] : path_prefix,
        open_timeout: overrides.fetch(:open_timeout, open_timeout),
        read_timeout: overrides.fetch(:read_timeout, read_timeout),
        write_timeout: overrides.fetch(:write_timeout, write_timeout),
        max_retries: overrides.fetch(:max_retries, max_retries)
      )
    end

    def inspect
      "#<#{self.class} url=#{url.inspect} api_key=#{api_key ? "[REDACTED]" : "nil"} " \
        "path_prefix=#{path_prefix.inspect}>"
    end

    private

    def validate!
      uri = URI.parse(url)
      raise ArgumentError, "url must use http or https" unless %w[http https].include?(uri.scheme)
      raise ArgumentError, "url must include a host" if uri.host.nil? || uri.host.empty?

      self
    rescue URI::InvalidURIError => e
      raise ArgumentError, "invalid url: #{e.message}"
    end
  end
end
