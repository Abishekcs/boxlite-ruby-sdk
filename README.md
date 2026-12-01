# BoxLite Ruby SDK

Ruby client for [BoxLite](https://github.com/boxlite-ai/boxlite). It talks to a running
`boxlite serve` over REST and streams command output over WebSocket, with no background threads
and no scheduler of its own.

The gem is named `boxlite-ruby-sdk`; require it as `boxlite`.

See [docs/design.md](docs/design.md) for the architecture and milestone plan.

```ruby
require "boxlite"

BoxLite::SimpleBox.open(image: "python:3.11-slim") do |box|
  result = box.exec("python", "-c", "print('hello')")
  puts result.stdout # "hello\n"
end # the box is removed here, even if the block raises
```

## Requirements

- Ruby 3.3 or newer.
- A reachable BoxLite server (`boxlite serve`).

## Install

```sh
gem install boxlite-ruby-sdk
```

Or add it to a Gemfile:

```ruby
gem "boxlite-ruby-sdk", "~> 0.15"
```

## Configure

Configuration comes from the environment by default:

| Variable | Meaning | Default |
| --- | --- | --- |
| `BOXLITE_REST_URL` | Server base URL | `http://localhost:8100` |
| `BOXLITE_API_KEY` | Bearer credential | unset |

Override it in code:

```ruby
BoxLite.configure(url: "https://api.example.com", api_key: ENV["BOXLITE_API_KEY"])
```

The API key is never logged; `BoxLite::Configuration#inspect` redacts it.

## Boxes

```ruby
client = BoxLite.client

box = client.create_box(image: "alpine:latest", name: "demo", cpus: 2, memory_mib: 512)
box.status        # "configured"
box.start         # initialize the VM
box.refresh       # re-read metadata
box.stop
box.remove(force: true)

client.boxes      # list boxes
client.get_box(box.id)
```

Create options follow the REST `CreateBoxRequest`: `image`, `name`, `cpus`, `memory_mib`,
`disk_size_gb`, `working_dir`, `env`, `entrypoint`, `cmd`, `user`, `auto_stop`, `auto_delete`,
`auto_resume`, `labels`, and `advanced`. Omit a value to use the server default.

`SimpleBox` owns a box for the duration of a block:

```ruby
BoxLite::SimpleBox.open(image: "alpine:latest") do |box|
  puts box.exec("uname", "-a").stdout
end
```

The block form always removes the box, with `force: true`, including when the block raises. If
removal also fails, the gem warns and lets the original exception propagate. Without a block,
`SimpleBox.open` returns an open box and the caller must call `#close`.

## Exec

```ruby
result = box.exec("sh", "-c", "printf out; printf err >&2")
result.stdout     # "out"
result.stderr     # "err"
result.exit_code  # 0
result.success?   # true
```

A non-zero exit is a normal result. Use `exec!` when it should raise `BoxLite::ExecFailed`:

```ruby
box.exec!("sh", "-c", "exit 3") # raises BoxLite::ExecFailed
```

Options: `env:`, `working_dir:`, `timeout:`, `tty:`, `user:`, and `stdin:`.

```ruby
box.exec("cat", stdin: "hello")
box.exec("sleep", "60", timeout: 5) # raises BoxLite::TimeoutError after killing the execution
```

### Streaming

`exec_stream` yields `BoxLite::Chunk` values as output arrives. Output is not accumulated.

```ruby
box.exec_stream("sh", "-c", "for i in 1 2 3; do echo $i; sleep 1; done") do |chunk|
  case chunk.stream
  when :stdout then print chunk.data
  when :stderr then warn chunk.data
  end
end
```

The server sends stdout and stderr as binary frames tagged with a channel byte, and the exit
code as a JSON text frame. Only one client may attach to an execution; a second attach raises
`BoxLite::ConflictError`. If the socket closes before an exit frame, the client reads
`GET /executions/{id}` once to recover the exit code.

## Errors

All errors inherit from `BoxLite::Error` and carry `code`, `status`, `request_id`, and `body`
when the server supplied them.

| Class | When |
| --- | --- |
| `ConnectionError` | Unreachable server, DNS failure, reset, dropped stream |
| `AuthenticationError` | 401 or 403 |
| `NotFoundError` | 404 |
| `ConflictError` | 409, including a second attach |
| `TimeoutError` | Open, read, or execution deadline |
| `APIError` | Any other non-2xx response |
| `ExecFailed` | `exec!` on a non-zero exit; `#result` holds the `ExecResult` |

`GET` and `HEAD` retry at most twice on a reset connection. `POST`, `PUT`, `DELETE`, and exec
are never retried.

## Fibers

The client performs every wait through scheduler-aware primitives: `Net::HTTP` for REST and
`read_nonblock`/`write_nonblock` plus `wait_readable`/`wait_writable` for WebSocket. Under any
host fiber scheduler, concurrent work overlaps without threads:

```ruby
BoxLite::SimpleBox.open(image: "alpine:latest") do |box|
  puts box.exec("echo", "hello").stdout
end
```

A fiber scheduler runs each unit of work in its own fiber. While one fiber waits on the server,
the scheduler runs another, so a slow exec does not block the process. The gem never installs a
scheduler.

There is no `Thread.new`, no `Fiber.set_scheduler`, and no internal reactor. Without a
scheduler, the same calls block the current thread and still work in a plain script.

## Development

```sh
bundle install
make test          # unit tests
make lint          # style
```

Integration tests need a running server and an image:

```sh
BOXLITE_INTEGRATION=1 \
BOXLITE_REST_URL=http://127.0.0.1:8100 \
make test-integration
```

`make coverage` writes a Cobertura report to `coverage/coverage.xml`.

## Releasing

The gem version lives in `lib/boxlite/version.rb` and must match the GitHub release tag
(`v0.15.0` publishes `0.15.0`). Before tagging:

1. Update `lib/boxlite/version.rb` and `CHANGELOG.md`.
2. Run `make test`, `make lint`, and `make build`.

The `Build Ruby Gem` workflow runs those checks, builds the gem, installs it into a clean
`GEM_HOME`, and pushes it to RubyGems when a GitHub release is published. Add a
`RUBYGEMS_API_KEY` repository secret from the RubyGems account that owns the gem; the workflow
fails before pushing if it is missing. The same workflow attaches the `.gem` to the GitHub
release for offline installs.

To publish by hand instead:

```sh
make build
gem push boxlite-ruby-sdk-*.gem
```

## Current scope

This release covers configuration, box lifecycle, exec, streaming, and `SimpleBox` cleanup.
Tar-based file upload/download, snapshots, clone/export/import, SSH, and embedded (daemonless)
mode are not part of it yet. Embedded mode over the C SDK, through the `ffi` gem, is planned as
a separate backend with the same public API.

## License

Apache-2.0.
