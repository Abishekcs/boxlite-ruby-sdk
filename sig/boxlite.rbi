# typed: strong

module BoxLite
  VERSION: String

  class Configuration
    DEFAULT_URL: String
    attr_reader url: String
    attr_accessor api_key: T.nilable(String)
    attr_accessor path_prefix: T.nilable(String)
    attr_accessor open_timeout: Numeric
    attr_accessor read_timeout: Numeric
    attr_accessor write_timeout: Numeric
    attr_accessor max_retries: Integer

    sig do
      params(
        url: T.nilable(String),
        api_key: T.nilable(String),
        path_prefix: T.nilable(String),
        open_timeout: Numeric,
        read_timeout: Numeric,
        write_timeout: Numeric,
        max_retries: Integer
      ).void
    end
    def initialize(url: nil, api_key: nil, path_prefix: nil, open_timeout: 10, read_timeout: 60,
                   write_timeout: 60, max_retries: 2); end

    sig { returns(URI::Generic) }
    def base_uri; end

    sig { params(overrides: T.untyped).returns(Configuration) }
    def with(**overrides); end
  end

  class Error < StandardError
    sig { returns(T.nilable(String)) }
    attr_reader code: T.nilable(String)

    sig { returns(T.nilable(Integer)) }
    attr_reader status: T.nilable(Integer)

    sig { returns(T.nilable(String)) }
    attr_reader request_id: T.nilable(String)
  end

  class ConnectionError < Error; end
  class AuthenticationError < Error; end
  class NotFoundError < Error; end
  class ConflictError < Error; end
  class TimeoutError < Error; end
  class APIError < Error; end

  class ExecResult
    sig { returns(String) }
    attr_reader stdout: String

    sig { returns(String) }
    attr_reader stderr: String

    sig { returns(T.nilable(Integer)) }
    attr_reader exit_code: T.nilable(Integer)

    sig { returns(T::Boolean) }
    def success?; end
  end

  class Chunk
    sig { returns(Symbol) }
    attr_reader stream: Symbol

    sig { returns(String) }
    attr_reader data: String

    sig { returns(T::Boolean) }
    def stdout?; end

    sig { returns(T::Boolean) }
    def stderr?; end
  end

  class ExecFailed < Error
    sig { returns(ExecResult) }
    attr_reader result: ExecResult
  end

  class Client
    sig { returns(Configuration) }
    attr_reader configuration: Configuration

    sig { params(configuration: Configuration).void }
    def initialize(configuration); end

    sig { returns(T::Hash[String, T.untyped]) }
    def config; end

    sig { returns(T::Hash[String, T.untyped]) }
    def me; end

    sig { params(options: T.untyped).returns(Box) }
    def create_box(**options); end

    sig { returns(T::Array[Box]) }
    def boxes; end

    sig { params(box_id: String).returns(Box) }
    def get_box(box_id); end

    sig { params(box_id: String).returns(Box) }
    def start_box(box_id); end

    sig { params(box_id: String).returns(Box) }
    def stop_box(box_id); end

    sig { params(box_id: String, force: T::Boolean).void }
    def remove_box(box_id, force: false); end
  end

  class Box
    sig { returns(String) }
    def id; end

    sig { returns(T.nilable(String)) }
    def status; end

    sig { returns(T::Boolean) }
    def running?; end

    sig { returns(Box) }
    def refresh; end

    sig { returns(Box) }
    def start; end

    sig { returns(Box) }
    def stop; end

    sig { params(force: T::Boolean).void }
    def remove(force: false); end

    sig { params(argv: T.untyped, options: T.untyped).returns(ExecResult) }
    def exec(*argv, **options); end

    sig { params(argv: T.untyped, options: T.untyped).returns(ExecResult) }
    def exec!(*argv, **options); end

    sig do
      params(argv: T.untyped, options: T.untyped, block: T.nilable(T.proc.params(chunk: Chunk).void))
        .returns(T.any(ExecResult, Enumerator))
    end
    def exec_stream(*argv, **options, &block); end
  end

  class SimpleBox
    sig { params(options: T.untyped, block: T.nilable(T.proc.params(box: SimpleBox).void)).returns(T.untyped) }
    def self.open(**options, &block); end

    sig { returns(String) }
    def id; end

    sig { returns(Box) }
    attr_reader box: Box

    sig { void }
    def close; end

    sig { returns(T::Boolean) }
    def closed?; end
  end

  class << self
    sig { returns(Configuration) }
    def configuration; end

    sig { params(value: Configuration).returns(Configuration) }
    def configuration=(value); end

    sig { params(options: T.untyped, block: T.nilable(T.proc.params(config: Configuration).void)).returns(Configuration) }
    def configure(**options, &block); end

    sig { returns(Client) }
    def client; end

    sig { void }
    def reset!; end
  end
end
