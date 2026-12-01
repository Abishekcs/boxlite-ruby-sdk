# frozen_string_literal: true

require "openssl"
require "socket"
require "uri"
require "websocket/driver"

module BoxLite
  module Streaming
    class WebSocket
      # Adapts a TCPSocket or SSLSocket to the interface websocket-driver expects.
      class Socket
        attr_reader :url

        def initialize(url, io)
          @url = url
          @io = io
        end

        def write(data)
          data = data.to_s
          offset = 0
          while offset < data.bytesize
            written = @io.write_nonblock(data.byteslice(offset, data.bytesize - offset), exception: false)
            case written
            when :wait_readable then @io.wait_readable
            when :wait_writable then @io.wait_writable
            else offset += written
            end
          end
          data.bytesize
        end
      end

      def initialize(url:, headers: {}, open_timeout: 10, read_timeout: 60)
        @url = url
        @headers = headers
        @open_timeout = open_timeout
        @read_timeout = read_timeout
        @events = []
        @opened = false
      end

      def connect
        uri = URI.parse(@url)
        raw = ::Socket.tcp(uri.host, uri.port, connect_timeout: @open_timeout)
        @io = uri.scheme == "wss" ? tls(raw, uri) : raw
        @driver = ::WebSocket::Driver.client(Socket.new(@url, @io))

        @headers.each { |name, value| @driver.set_header(name, value) }
        @driver.on(:open) { @events << [:open] }
        @driver.on(:message) { |event| @events << [:message, event.data] }
        @driver.on(:error) { |event| @events << [:error, event.message] }
        @driver.on(:close) { |event| @events << [:close, event.code, event.reason] }

        @driver.start
        wait_for_open
        self
      rescue BoxLite::Error
        close
        raise
      rescue SystemCallError, SocketError, OpenSSL::SSL::SSLError => e
        close
        raise ConnectionError, e.message
      end

      # Yields events until close. +timeout+ is an idle timeout: it resets
      # whenever bytes arrive, so a long execution that keeps receiving
      # keepalive pings is not cut off.
      def each_event(timeout: @read_timeout)
        return enum_for(:each_event, timeout: timeout) unless block_given?

        loop do
          read_event(timeout)
          while (event = @events.shift)
            yield event
            return if event.first == :close
          end
        end
      end

      def write_binary(data)
        @driver.binary(data.to_s)
      end

      def write_text(data)
        @driver.text(data.to_s)
      end

      def close
        begin
          @driver&.close
        rescue StandardError
          nil
        end
        begin
          @io&.close
        rescue IOError, SystemCallError
          nil
        end
      end

      private

      def wait_for_open
        deadline = monotonic + @open_timeout

        until @opened
          read_event(deadline - monotonic)

          status = @driver.status
          raise upgrade_error(status) if status && status != 101

          event = @events.shift
          case event&.first
          when :open then @opened = true
          when :error then raise ConnectionError, event[1]
          when :close then raise ConnectionError, "websocket closed during handshake"
          end
        end
      end

      def read_event(timeout)
        raise TimeoutError, "websocket read timed out" if timeout && timeout <= 0

        chunk = @io.read_nonblock(16_384, exception: false)
        case chunk
        when :wait_readable
          @io.wait_readable(timeout) or raise TimeoutError, "websocket read timed out"
        when :wait_writable
          @io.wait_writable(timeout) or raise TimeoutError, "websocket read timed out"
        when nil
          @events << [:close, 1000, "eof"]
        else
          @driver.parse(chunk)
        end
      rescue IOError, SystemCallError, OpenSSL::SSL::SSLError => e
        raise ConnectionError, e.message
      end

      def tls(io, uri)
        context = OpenSSL::SSL::SSLContext.new
        context.set_params
        ssl = OpenSSL::SSL::SSLSocket.new(io, context)
        ssl.hostname = uri.host
        ssl.sync_close = true

        loop do
          case ssl.connect_nonblock(exception: false)
          when :wait_readable
            ssl.to_io.wait_readable(@open_timeout) or raise TimeoutError, "TLS handshake timed out"
          when :wait_writable
            ssl.to_io.wait_writable(@open_timeout) or raise TimeoutError, "TLS handshake timed out"
          else
            break
          end
        end

        ssl
      end

      def upgrade_error(status)
        message = "websocket upgrade failed with HTTP #{status}"
        case status
        when 401, 403 then AuthenticationError.new(message, status: status)
        when 404 then NotFoundError.new(message, status: status)
        when 409 then ConflictError.new(message, status: status)
        else APIError.new(message, status: status)
        end
      end

      def monotonic
        Process.clock_gettime(Process::CLOCK_MONOTONIC)
      end
    end
  end
end
