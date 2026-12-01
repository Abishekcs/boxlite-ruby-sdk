# frozen_string_literal: true

require "base64"
require "digest/sha1"
require "socket"

# A tiny single-connection WebSocket server for transport tests. It speaks the
# handshake and frames directly so the test does not depend on the same
# library the client uses.
class FakeWebSocketServer
  GUID = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"

  attr_reader :port

  def initialize(status: 101, &handler)
    @server = TCPServer.new("127.0.0.1", 0)
    @port = @server.addr[1]
    @status = status
    @handler = handler
    @thread = Thread.new { serve }
  end

  def url(path = "/")
    "ws://127.0.0.1:#{port}#{path}"
  end

  def close
    @thread.kill
    @server.close
  rescue IOError
    nil
  end

  private

  def serve
    socket = @server.accept
    request = read_headers(socket)
    key = request[/Sec-WebSocket-Key:\s*(\S+)/i, 1]

    if @status != 101
      socket.write("HTTP/1.1 #{@status} Error\r\nContent-Length: 0\r\nConnection: close\r\n\r\n")
      socket.close
      return
    end

    accept = Base64.strict_encode64(Digest::SHA1.digest("#{key}#{GUID}"))
    socket.write(
      "HTTP/1.1 101 Switching Protocols\r\n" \
      "Upgrade: websocket\r\n" \
      "Connection: Upgrade\r\n" \
      "Sec-WebSocket-Accept: #{accept}\r\n\r\n"
    )

    @handler&.call(Connection.new(socket))
  ensure
    begin
      socket&.close
    rescue IOError
      nil
    end
  end

  def read_headers(socket)
    headers = +""
    headers << socket.readpartial(1) until headers.end_with?("\r\n\r\n")
    headers
  end

  # Server side of one connection.
  class Connection
    def initialize(socket)
      @socket = socket
    end

    def send_text(payload)
      send_frame(0x1, payload)
    end

    def send_binary(payload)
      send_frame(0x2, payload)
    end

    def send_close(code = 1000)
      send_frame(0x8, [code].pack("n"))
    end

    # Returns [opcode, payload] for the next client frame.
    def read_frame
      first, second = @socket.read(2).bytes
      opcode = first & 0x0f
      masked = second.anybits?(0x80)
      length = second & 0x7f
      length = @socket.read(2).unpack1("n") if length == 126
      length = @socket.read(8).unpack1("Q>") if length == 127
      mask = masked ? @socket.read(4).bytes : nil
      payload = length.zero? ? "".b : @socket.read(length).to_s.b
      payload = unmask(payload, mask) if mask
      [opcode, payload]
    end

    private

    def send_frame(opcode, payload)
      payload = payload.to_s.b
      header = [0x80 | opcode].pack("C")
      header << if payload.bytesize < 126
                  [payload.bytesize].pack("C")
                elsif payload.bytesize < 65_536
                  [126, payload.bytesize].pack("Cn")
                else
                  [127, payload.bytesize].pack("CQ>")
                end
      @socket.write(header + payload)
    end

    def unmask(payload, mask)
      payload.bytes.each_with_index.map { |byte, index| byte ^ mask[index % 4] }.pack("C*")
    end
  end
end
