# Piwork Helper protocol

Piwork Helper listens on `~/.piwork/run/native-helper.sock`. The socket and its
parent directory are user-private (`0600` and `0700`). Each frame is one UTF-8
JSON object terminated by exactly LF. Frames larger than 1 MiB, malformed JSON,
unsupported protocol versions, and unterminated final frames are rejected.

Every request contains:

```json
{"type":"hello","version":1,"id":"request-id"}
```

The handshake returns `helperVersion`, `protocolVersion`, `capabilities`,
`pid`, and `platformVersion`. Action requests use the `action` type, one of the
advertised capability names, a display name, and an absolute `filePath` below
Piwork's private staging root. The helper canonicalizes and validates the path
before every action.

Cancellation is explicit:

```json
{"type":"cancel","version":1,"id":"request-id","operationId":"operation-id"}
```

Piwork binds responses to the request id and protocol version. It enforces its
own timeout and maximum frame size and destroys the connection after the
terminal response. Product-facing API results never include `filePath`.

Protocol version 1 capabilities:

- `file.quickLook`
- `file.open`
- `file.openWith`
- `file.print`
- `file.saveAs`
- `file.revealExport`
- `file.share`
- `file.nativeEdit`
