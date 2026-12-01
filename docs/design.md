# Ruby SDK: REST-first plan

**Status:** Proposed

## TL;DR

Add `sdks/ruby/`, a pure-Ruby `boxlite` gem that talks to `boxlite serve` over REST and uses
Ruby fibers for concurrency. Version 0.1 covers box lifecycle, exec with WebSocket streaming,
file transfer, and guaranteed cleanup. Embedded mode over the C SDK through `ffi` follows as a
second gem with the same public API.

![Ruby SDK architecture and milestone plan](assets/ruby-sdk/boxlite-ruby-sdk.png)

Editable source: [boxlite-ruby-sdk.excalidraw](assets/ruby-sdk/boxlite-ruby-sdk.excalidraw).

## Problem

BoxLite ships Python, Node.js, Go, C and Rust SDKs, but no Ruby one. A Ruby application that
wants a sandbox must shell out to the CLI or hand-roll the REST client. The attached plan is a
good starting point, but it has three problems that change the implementation:

- Its exec-streaming assumption is wrong. The server's canonical streaming path is a WebSocket
  attach, not SSE. `startExecution` documents attach as the way to read stdio, and
  `attachExecution` defines the frame protocol. There is no SSE variant in the contract.
  [Exec operation](https://github.com/boxlite-ai/boxlite/blob/main/openapi/box.openapi.yaml#L859-L920),
  [Attach operation](https://github.com/boxlite-ai/boxlite/blob/main/openapi/box.openapi.yaml#L1049-L1130)
- Its request fields are stale. Exec takes `command` plus `args`, not `cmd`. Create takes
  `auto_stop` and `auto_delete` (seconds), not `auto_remove`.
  [ExecRequest](https://github.com/boxlite-ai/boxlite/blob/main/openapi/box.openapi.yaml#L4089-L4125),
  [CreateBoxRequest](https://github.com/boxlite-ai/boxlite/blob/main/openapi/box.openapi.yaml#L3468-L3600)
- It assumed the gem would stay in this monorepo. The released gem now lives in the standalone
  [`boxlite-ruby-sdk`](https://github.com/Abishekcs/boxlite-ruby-sdk) repository, so its pure-Ruby
  toolchain can release on its own cadence without the Rust workspace build.

Fibers are the reason the REST backend comes first. Ruby's fiber scheduler yields on I/O hooks,
and `Net::HTTP` performs its reads and writes with `read_nonblock`/`write_nonblock` followed by
`wait_readable`/`wait_writable`, which call the scheduler's `io_wait` hook. A REST client
therefore gets real concurrency with no threads. An FFI client calls blocking C functions and
would need a pump thread plus cross-thread result delivery before fibers could wait on it.

## Scope

Version 0.1 is a REST client against a running `boxlite serve`:

- Configuration from `BOXLITE_REST_URL` and `BOXLITE_API_KEY`.
- `GET /v1/config`, `GET /v1/me`, and optional `path_prefix` routing.
- Create, get, list, start, stop, and remove boxes.
- Exec with WebSocket streaming, stdin opt-in, timeout and kill.
- Tar-based upload and download.
- `SimpleBox.open` with guaranteed cleanup on success and on error.
- Fiber-safe I/O under any `Fiber.scheduler`; blocking when no scheduler is installed.
- Unit, contract, fiber and opt-in integration tests; a published gem and CI.

Not in 0.1: embedded/daemonless mode, starting or supervising `boxlite serve`, snapshots,
clone, export/import, agents, metrics, SSH, tunnels, Rails generators, and Windows. Those
surfaces are either absent from the public API or need their own design.

Acceptance: the three-line example runs against a local server, the block form removes its box
when the block raises, and eight concurrent exec calls under a scheduler finish in roughly the
time of one.

## Related work and lessons

| Method | Projects | Trade-offs | Stance | Reason |
| --- | --- | --- | --- | --- |
| REST client with stdlib HTTP and fibers | Async, Falcon | Needs a running server; no native packaging; concurrency comes from the host scheduler | **Pick** | No threads, no reactor of our own, and the only backend that matches the fiber requirement directly |
| WebSocket attach via `websocket-driver` and a raw socket | websocket-driver, async-websocket | One runtime dependency; handshake, masking and fragmentation are already solved; I/O stays scheduler-aware | **Pick** | The contract has no SSE path, and libraries that own a reactor would fight the host scheduler |
| FFI over the C SDK | BoxLite Go SDK (CGO), `ffi`-based gems such as `ruby-libvirt` and `ffi-rzmq` | Embedded mode, but per-platform native packaging, manual ownership, and a pump thread for fibers | **Phase 2** | Correct long-term backend, wrong first release under the fiber constraint |
| Rust native extension (magnus/rb-sys) | BoxLite Python (PyO3), BoxLite Node (napi-rs) | Best API parity and no C ABI duplication, but a compiler on the build host and platform gems | **Reject for 0.1** | Repeats the FFI packaging cost; REST already meets the goal |
| CLI subprocess | None | No typed results, streaming or lifecycle objects | **Reject** | Not an SDK |

Ruby's scheduler contract makes the split explicit: `io_wait`, `kernel_sleep`, `block`,
`unblock` and `fiber_interrupt` are mandatory hooks, and `block` is what lets a fiber wait on a
thread-backed result without blocking the scheduler.
[Fiber::Scheduler](https://docs.ruby-lang.org/en/master/Fiber/Scheduler.html)

The gem targets Ruby 3.3 or newer, the floor for the current fiber scheduler ecosystem, and
never installs a scheduler of its own. Any host that implements `Fiber::Scheduler` can run
concurrent requests without threads.

`websocket-driver` is protocol-only: it generates client handshakes, masks frames, reassembles
fragments, dispatches text/binary/ping/pong/close, and replies to pings. Callers supply the
socket's `url` and `write`, which is exactly what a fiber-aware raw socket needs. It also
exposes the handshake `status` and `headers`, so a 409 from a second attach can be mapped before
the stream starts. [websocket-driver](https://github.com/faye/websocket-driver-ruby)

## How it works

The gem has five layers, each usable without the one above it:

```
SimpleBox        block form and cleanup
Box              one box handle: exec, stream, files, lifecycle
Client           REST resources and URL construction
HTTP             Net::HTTP wrapper: auth, timeouts, retries, error mapping
WebSocket        raw socket + websocket-driver: frames, deadline, 409
```

```ruby
BoxLite::SimpleBox.open(image: "python:3.11-slim") do |box|
  result = box.exec("python", "-c", "print('hi')")
  puts result.stdout      # "hi\n"
  puts result.exit_code   # 0
end                       # removed here, including when the block raises
```

### Fibers

- No `Thread.new`, no `Fiber.set_scheduler`, and no internal event loop. The host owns
  scheduling.
- One connection per request. `Client` and `Box` are not shared across fibers; configuration is
  immutable.
- Every wait goes through a scheduler-aware primitive: `Net::HTTP` for REST, and
  `read_nonblock`/`write_nonblock` plus `wait_readable`/`wait_writable` for WebSocket.
- No mutex is held across I/O. No `Timeout.timeout`; timeouts come from `Net::HTTP` and the
  stream deadline.
- When `Fiber.scheduler` is nil, the same code blocks the thread and still works in a plain
  script.

### Exec and streaming

`POST /v1/boxes/{id}/exec` with `{command, args, env, working_dir, timeout_seconds, tty, user}`
returns `{execution_id}`, then `GET /v1/boxes/{id}/executions/{exec_id}/attach?stdin=0|1`
upgrades to a WebSocket. Server binary frames are `[channel:u8][payload]` with channel `0x01`
for stdout and `0x02` for stderr; text frames are `{"type":"exit","exit_code":N}` or
`{"type":"error",...}`. Only one client may attach; a second attach returns 409. The exec keeps
running across a close, so the client can reconnect or fall back to
`GET /v1/boxes/{id}/executions/{exec_id}`.

`exec` starts the execution, attaches read-only, collects output until exit, and returns an
`ExecResult`; a non-zero exit is a result, not an exception. `exec_stream` yields chunks in
arrival order. A client deadline that expires calls `DELETE` on the execution, which sends
SIGKILL and evicts the session, then raises `TimeoutError`. The server pings every 15 seconds
and the driver answers automatically; a 45-second silence is a dead connection.

### HTTP and errors

`GET /v1/config` is unauthenticated and used for capability discovery. `GET /v1/me` supplies
`path_prefix`; deployments that do not use a routing slot return null, and the client then
builds `/v1/boxes/...` with no segment. The contract names the field `path_prefix`; some
servers serialize it as `prefix`, which milestone 0 confirms.

Requests send `Authorization: Bearer` when configured and never log the key. TLS verification
stays on. `GET`/`HEAD` retry at most twice on connection reset with short backoff; `POST`,
`PUT`, `DELETE` and exec are never retried. Error bodies arrive as
`{"error":{"code","message","type","request_id"}}` in the canonical model, with legacy flat
`{"code","message"}` accepted for `boxlite serve`; both map to the same exception classes.
[ErrorResponse](https://github.com/boxlite-ai/boxlite/blob/main/openapi/box.openapi.yaml#L3136-L3165)

| Class | When |
| --- | --- |
| `ConnectionError` | Unreachable server, DNS failure, reset |
| `AuthenticationError` | 401 or 403 |
| `NotFoundError` | 404 |
| `ConflictError` | 409, including a second attach |
| `TimeoutError` | Open, read or exec deadline |
| `APIError` | Any other non-2xx; carries status, code, message |
| `ExecFailed` | Only from `exec!` on a non-zero exit |

### Cleanup

`SimpleBox.open` removes the box in an `ensure`, with `force: true` for a running box. If
removal fails, it warns and re-raises the original exception. `SimpleBox.new` returns an open
box and requires `close`. No finalizers: network calls from a finalizer are unsafe. Create is
not retried; an unnamed create interrupted after admission can leak, so the client passes an
idempotency key and documents the recovery route through `GET /boxes`.

### Files

Upload builds a tar archive with stdlib `Gem::Package::TarWriter` and sends
`PUT /v1/boxes/{id}/files?path=...&overwrite=...` as `application/x-tar`; download sends
`GET /v1/boxes/{id}/files?path=...&follow_symlinks=...` and reads it with
`Gem::Package::TarReader`. The spec's directory semantics apply: a `/.` suffix means a
directory's contents, and archives cannot cross a mount boundary.

### Repository layout

The gem is pure Ruby (`platform = ruby`), so a Cargo workspace member is not needed. The
released gem lives in the standalone
[`boxlite-ruby-sdk`](https://github.com/Abishekcs/boxlite-ruby-sdk) repository:

```
boxlite-ruby-sdk.gemspec  Gemfile  Rakefile  Makefile  .rubocop.yml
README.md  CHANGELOG.md  LICENSE
lib/boxlite.rb
lib/boxlite/{version,configuration,errors,http,client,box,simple_box,exec_result,paths}.rb
lib/boxlite/streaming/websocket.rb
sig/boxlite.rbi
spec/{unit,integration,support}
examples/hello.rb
.github/workflows/test.yml  .github/workflows/build-ruby.yml
```

- `boxlite` is free on RubyGems at the time of writing, so no fallback name is needed.
- The version follows the BoxLite release line (`0.15.0`) rather than starting an independent
  `0.1.0` line, so SDK and runtime versions stay comparable.
- `test.yml` runs the unit suite and lint on each supported Ruby. `build-ruby.yml` builds the
  gem, installs it into a clean `GEM_HOME`, and publishes it to RubyGems when a GitHub release
  is published.
- The monorepo keeps the Ruby reference page at `docs/reference/ruby/README.md` and links to
  the standalone repository for the gem source and release notes.

## Milestones

| Milestone | Work | Done when |
| --- | --- | --- |
| M0. Contract and fiber spike | Run `boxlite serve`; exercise config, me, create, lifecycle, exec, attach and files; confirm prefix, error envelope, 409, create fields and tar behavior; record fixtures; prove `Net::HTTP` and a raw SSL WebSocket yield under a scheduler | Findings recorded, fixtures committed, both spikes pass |
| M1. Core client | Gem skeleton, configuration, `HTTP`, errors, create/get/list/start/stop/remove | Unit tests pass, lifecycle works against the server |
| M2. Exec | Start, WebSocket attach, frame decode, `ExecResult`, `exec_stream`, deadline and kill, status fallback | Unit and contract tests pass; real exec streams in integration |
| M3. SimpleBox | Block form, `ensure` cleanup, `new`/`close` | Cleanup tests pass on success and on raise |
| M4. Files | Tar upload/download with stdlib tar | Round-trip test passes against the server |
| M5. Fiber concurrency | Scheduler concurrency test, README and reference docs | Eight concurrent execs finish near one call's time |
| M6. Release | Changelog, gem build, CI, RubyGems push | `gem install boxlite-ruby-sdk` works and the quick start runs |

## Validation

| Claim or risk | Check | Expected |
| --- | --- | --- |
| The happy path works | Integration test with `BOXLITE_INTEGRATION=1` | Create, exec, read stdout, remove |
| Cleanup is unconditional | Raise inside `SimpleBox.open` | Box is removed; original error propagates |
| Non-zero exit is not an exception | Run `sh -c "exit 3"` | `ExecResult#exit_code == 3`, `success?` false |
| Status mapping is correct | 401, 404, 409 and a dropped socket | The matching class, with server code and message |
| Exec is never retried | WebMock assertion on POST count | One request after a reset |
| Secrets stay out of logs | Inspect error messages and `inspect` output | The API key never appears |
| Fibers really overlap | N delayed calls under a scheduler | Elapsed time close to one call, not N |
| WebSocket frames decode | Fake server sends stdout, stderr, exit | Chunks in order, then exit code |
| Attach conflicts map | Second attach on one execution | `ConflictError`, no stream started |
| Prefix handling is right | Fixtures for null and non-null `path_prefix` | URLs include the segment only when set |
| Tar semantics match | Upload and download a directory, including `/.` | Files land and return as the server documents |
| The gem installs clean | Build and install the `.gem` in a clean container | `require "boxlite"` and quick start succeed |

## Open questions

- **`path_prefix` vs `prefix`.** The schema says `path_prefix`; older servers serialize
  `prefix`. Milestone 0 settles whether the client needs a compatibility read.
- **Error envelope.** The canonical model nests under `error`; `boxlite serve` may return the
  flat legacy shape. Both are accepted, but fixtures decide which one the server actually emits.
- **TLS handshake under a scheduler.** `OpenSSL::SSL::SSLSocket` delegates readiness to its
  underlying IO, but the handshake path needs the M0 spike to confirm it yields rather than
  blocking the thread.
- **WebSocket handshake failure.** The driver exposes status and headers, but the exact event
  sequence on a 409 or 404 must be confirmed before relying on it.
- **Version line.** The plan follows the workspace version. If the team prefers an independent
  gem lifecycle, the alternative is a documented `0.1.0` start.

## Phase 2: embedded mode over the C SDK

The REST gem needs a server. A second gem, `boxlite-ffi` (or `boxlite/embedded`), wraps
`libboxlite` with the `ffi` gem and exposes the same `SimpleBox`, `Box`, `ExecResult` and error
classes, selected by configuration. It is a separate gem so the REST gem stays pure Ruby and
dependency-light.

The C SDK's post-and-drain model fits fibers: a dedicated pump thread calls
`boxlite_runtime_drain`, callbacks run on that Ruby thread, and a waiting fiber suspends through
`Fiber.scheduler.block` (a mandatory scheduler hook) with a queue-backed result, or blocks
directly when no scheduler exists. Native ownership rules, box-handle thread affinity and
per-platform packaging (macOS ARM64, Linux x86_64 and ARM64) are the reasons this is not 0.1.
