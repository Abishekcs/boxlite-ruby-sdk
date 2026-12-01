# frozen_string_literal: true

require_relative "box"

module BoxLite
  # A box with a scoped lifetime.
  #
  #   BoxLite::SimpleBox.open(image: "alpine") do |box|
  #     puts box.exec("echo", "hi").stdout
  #   end
  #
  # The box is removed when the block ends, including when it raises. Without
  # a block, the caller owns the box and must call #close.
  class SimpleBox
    def self.open(**, &)
      box = new(**)
      return box unless block_given?

      run_block(box, &)
    end

    def self.run_block(box)
      failure = nil
      begin
        yield box
      rescue Exception => e # rubocop:disable Lint/RescueException
        failure = e
        raise
      ensure
        begin
          box.close
        rescue StandardError => e
          warn "boxlite: failed to remove box #{box.id}: #{e.message}"
          raise e if failure.nil?
        end
      end
    end
    private_class_method :run_block

    attr_reader :box

    def initialize(**)
      @box = BoxLite.client.create_box(**)
      @closed = false
    end

    def id
      @box.id
    end

    def status
      @box.status
    end

    def exec(...)
      @box.exec(...)
    end

    def exec!(...)
      @box.exec!(...)
    end

    def exec_stream(...)
      @box.exec_stream(...)
    end

    def start
      @box.start
    end

    def stop
      @box.stop
    end

    def refresh
      @box.refresh
      self
    end

    def close
      return if @closed

      @closed = true
      @box.remove(force: true)
    end
    alias remove close

    def closed?
      @closed
    end
  end
end
