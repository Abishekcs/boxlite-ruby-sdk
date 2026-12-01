# frozen_string_literal: true

require_relative "boxlite/version"
require_relative "boxlite/errors"
require_relative "boxlite/configuration"
require_relative "boxlite/paths"
require_relative "boxlite/http"
require_relative "boxlite/exec_result"
require_relative "boxlite/streaming/websocket"
require_relative "boxlite/box"
require_relative "boxlite/client"
require_relative "boxlite/simple_box"

# Ruby SDK for BoxLite.
#
#   BoxLite.configure(url: "http://localhost:8100", api_key: ENV["BOXLITE_API_KEY"])
#
#   BoxLite::SimpleBox.open(image: "alpine") do |box|
#     puts box.exec("echo", "hello").stdout
#   end
module BoxLite
  class << self
    def configuration
      @configuration ||= Configuration.new
    end

    def configuration=(value)
      @configuration = value
      @client = nil
    end

    # Sets options directly or yields the configuration for mutation.
    def configure(**options)
      if block_given?
        yield configuration
        @client = nil
      elsif !options.empty?
        self.configuration = configuration.with(**options)
      end
      configuration
    end

    def client
      @client ||= Client.new(configuration)
    end

    # Drops the cached configuration and client. Intended for tests.
    def reset!
      @configuration = nil
      @client = nil
    end
  end
end
