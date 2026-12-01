# frozen_string_literal: true

module BoxLiteSpec
  # A stand-in for BoxLite::Client that records calls and returns canned data.
  class FakeClient
    attr_reader :socket, :execution_info, :started, :killed, :opened

    def initialize(socket:, execution_info: nil)
      @socket = socket
      @execution_info = execution_info
      @started = []
      @killed = []
      @opened = []
    end

    def box_path(*segments)
      "/v1/boxes/#{segments.join("/")}"
    end

    def start_execution(box_id, body)
      started << [box_id, body]
      { "execution_id" => "e1" }
    end

    def open_websocket(path, query:, read_timeout: nil)
      opened << { path: path, query: query, read_timeout: read_timeout }
      raise socket if socket.is_a?(Exception)

      socket
    end

    def kill_execution(box_id, execution_id)
      killed << [box_id, execution_id]
    end

    def execution(_box_id, _execution_id)
      execution_info
    end
  end

  # A stand-in for BoxLite::Streaming::WebSocket that yields canned events.
  class FakeSocket
    attr_reader :written

    def initialize(events, error: nil)
      @events = events
      @error = error
      @written = []
      @closed = false
    end

    def each_event
      raise @error if @error

      @events.each do |event|
        yield event
        break if event.first == :close
      end
    end

    def write_binary(data)
      @written << [:binary, data]
    end

    def write_text(data)
      @written << [:text, data]
    end

    def close
      @closed = true
    end

    def closed?
      @closed
    end
  end

  class FakeBox
    attr_reader :id, :removals, :removal_error

    def initialize(id:, removals: [], removal_error: nil)
      @id = id
      @removals = removals
      @removal_error = removal_error
    end

    def remove(force: false)
      removals << force
      raise removal_error if removal_error

      nil
    end

    def exec(*args)
      args
    end
  end

  class FakeCreateClient
    attr_reader :box

    def initialize(box:)
      @box = box
    end

    def create_box(**_options)
      box
    end
  end
end
