# frozen_string_literal: true

require "spec_helper"

RSpec.describe BoxLite::Streaming::WebSocket do
  def start_server(status: 101, &handler)
    FakeWebSocketServer.new(status: status, &handler)
  end

  it "performs the handshake and reads binary and text frames" do
    server = start_server do |connection|
      connection.send_binary("\x01hello".b)
      connection.send_text(JSON.generate({ "type" => "exit", "exit_code" => 0 }))
      connection.send_close
    end

    socket = described_class.new(url: server.url("/attach"), read_timeout: 2).connect
    events = []
    socket.each_event(timeout: 2) { |event| events << event }

    expect(events).to include([:message, "\x01hello".b])
    expect(events).to include([:message, JSON.generate({ "type" => "exit", "exit_code" => 0 })])
    expect(events.last.first).to eq(:close)
  ensure
    socket&.close
    server&.close
  end

  it "writes masked client frames" do
    received = Queue.new
    server = start_server do |connection|
      received << connection.read_frame
      received << connection.read_frame
      connection.send_close
    end

    socket = described_class.new(url: server.url("/attach"), read_timeout: 2).connect
    socket.write_binary("hi")
    socket.write_text(JSON.generate({ "type" => "stdin_eof" }))
    socket.each_event(timeout: 2) { |_event| nil }

    expect(received.pop).to eq([0x2, "hi"])
    expect(received.pop).to eq([0x1, JSON.generate({ "type" => "stdin_eof" })])
  ensure
    socket&.close
    server&.close
  end

  {
    401 => BoxLite::AuthenticationError,
    404 => BoxLite::NotFoundError,
    409 => BoxLite::ConflictError,
    500 => BoxLite::APIError
  }.each do |status, klass|
    it "maps an HTTP #{status} upgrade failure to #{klass}" do
      server = start_server(status: status)

      expect do
        described_class.new(url: server.url("/attach"), open_timeout: 2).connect
      end.to raise_error(klass)
    ensure
      server&.close
    end
  end

  it "raises TimeoutError when no frame arrives before the idle timeout" do
    server = start_server do |_connection|
      sleep 1
    end

    socket = described_class.new(url: server.url("/attach"), read_timeout: 2).connect

    expect do
      socket.each_event(timeout: 0.1) { |_event| nil }
    end.to raise_error(BoxLite::TimeoutError)
  ensure
    socket&.close
    server&.close
  end
end
