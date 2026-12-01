# Changelog

## 0.15.0

Initial Ruby SDK.

- REST client for `boxlite serve`: configuration, `GET /v1/config`, `GET /v1/me`, and
  `path_prefix` discovery.
- Box lifecycle: create, list, get, start, stop, and remove.
- Exec over WebSocket attach, with stdout/stderr chunks, exit codes, stdin, timeout, and kill.
- `exec_stream` for chunk-by-chunk output and `exec!` for non-zero exits.
- `SimpleBox.open` with unconditional cleanup, including when the block raises.
- Fiber-safe I/O through `Net::HTTP` and scheduler-aware raw sockets; no background threads.
- Typed errors mapped from the canonical and legacy error envelopes.
