# frozen_string_literal: true

require "json"
require "uri"

require_relative "errors"
require_relative "http"
require_relative "paths"

module BoxLite
  # REST resources for a BoxLite server.
  #
  # A client is cheap and stateless apart from the discovered path prefix, so a
  # single client may be shared by fibers. One HTTP connection is opened per
  # request.
  class Client
    attr_reader :configuration

    def initialize(configuration)
      @configuration = configuration
      @http = HTTP.new(configuration)
      @path_prefix = configuration.path_prefix
      @prefix_resolved = !@path_prefix.nil? && !@path_prefix.empty?
    end

    # Server defaults, limits and capabilities. Unauthenticated.
    def config
      @http.get(root_path("config"), auth: false)
    end

    # Identity and scopes for the configured credential. Also discovers the
    # routing slot used by box-scoped URLs.
    def me
      data = @http.get(root_path("me"))
      remember_prefix(data)
      data
    end

    def create_box(**options)
      body = create_box_body(options)
      Box.new(self, @http.post(path("boxes"), body: body,
                                              idempotency_key: options[:idempotency_key]))
    end

    def boxes
      data = @http.get(path("boxes"))
      Array(data.is_a?(Hash) ? data["boxes"] : data).map { |entry| Box.new(self, entry) }
    end

    def get_box(box_id)
      Box.new(self, @http.get(box_path(box_id)))
    end

    def start_box(box_id)
      Box.new(self, @http.post(box_path(box_id, "start")))
    end

    def stop_box(box_id)
      Box.new(self, @http.post(box_path(box_id, "stop")))
    end

    def remove_box(box_id, force: false)
      @http.delete(box_path(box_id), query: force ? { "force" => "true" } : nil)
      nil
    end

    def start_execution(box_id, body, idempotency_key: nil)
      @http.post(box_path(box_id, "exec"), body: body, idempotency_key: idempotency_key)
    end

    def execution(box_id, execution_id)
      @http.get(box_path(box_id, "executions", execution_id))
    end

    def kill_execution(box_id, execution_id)
      @http.delete(box_path(box_id, "executions", execution_id))
      nil
    end

    # Absolute ws:// or wss:// URL for a path relative to the API root.
    def websocket_url(path, query: nil)
      base = configuration.base_uri
      uri = base.dup
      uri.scheme = base.scheme == "https" ? "wss" : "ws"
      uri.path = Paths.join(base.path, path)
      uri.query = query && !query.empty? ? URI.encode_www_form(query) : nil
      uri.to_s
    end

    def auth_headers
      key = configuration.api_key
      key ? { "Authorization" => "Bearer #{key}" } : {}
    end

    def open_websocket(path, query: nil, read_timeout: nil)
      Streaming::WebSocket.new(
        url: websocket_url(path, query: query),
        headers: auth_headers,
        open_timeout: configuration.open_timeout,
        read_timeout: read_timeout || configuration.read_timeout
      ).connect
    end

    # Path under the API root, including the routing slot when one is set.
    def path(*segments)
      prefix = resolved_prefix
      parts = ["v1"]
      parts << prefix if prefix
      parts.concat(segments.map(&:to_s))
      "/#{parts.reject(&:empty?).join("/")}"
    end

    def box_path(box_id, *segments)
      path("boxes", box_id, *segments)
    end

    # Path under /v1 without the routing slot.
    def root_path(*segments)
      "/#{(["v1"] + segments.map(&:to_s)).join("/")}"
    end

    private

    def create_box_body(options)
      options = options.dup
      options.delete(:idempotency_key)
      options.delete(:image) if options[:image].nil?
      options.compact
    end

    def resolved_prefix
      return @path_prefix if @prefix_resolved
      return nil unless configuration.api_key

      remember_prefix(@http.get(root_path("me")))
      @path_prefix
    end

    def remember_prefix(data)
      return unless data.is_a?(Hash)

      prefix = data["path_prefix"] || data["prefix"]
      prefix = prefix.to_s
      @path_prefix = prefix.empty? ? nil : prefix
      @prefix_resolved = true
    end
  end
end
