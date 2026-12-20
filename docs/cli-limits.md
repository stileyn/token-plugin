# Local CLI account limits

CLI adapters are in development. Ordinary builds do not yet create account connections.
The current contract tests qualify Codex 0.179.0 response decoding. Process trust,
connection setup and OpenCode Go integration are being added in the same change.

Codex requires a ChatGPT user and workspace from `account/read`, unchanged around the
limit response. The response must match the workspace and contain a typed permission
field that the supported client validates against both user and workspace. Missing proof
requires reconnection. Invalid counters after valid identity proof are a response error.
No email address, credential, prompt or usage report is needed.

Keyed model allowances take precedence over the legacy summary. Legacy fallback preserves
the logical bucket identity and remains partial. An empty keyed map cannot erase pending
windows. Human window labels use reported durations. Reset values are explicit Unix seconds.
A percentage or account-wide permission does not establish a per-window provider block.

The supported contract is defined by the [versioned account protocol](https://github.com/openai/codex/blob/rust-v0.179.0/codex-rs/app-server-protocol/src/protocol/v2/account.rs)
and [account handler](https://github.com/openai/codex/blob/rust-v0.179.0/codex-rs/app-server/src/request_processors/account_processor.rs).
Desktop, live-account and physical accessibility checks require separate authorization.

OpenCode Go response contracts are qualified against version 2.6.5. Require the active
native stored OAuth connection and the same location around the usage response. The
observed workspace completes the binding. This is a client connection lifetime, not a
verified member identity or an Orca association. In-place credential replacement and
switch-back cannot be detected from these public snapshots. Reconnect after such changes.

Require the same supported managed-service version and nonzero process ID around a read.
Do not replace an existing service. The query can start the client's service, refresh its
own authentication and provider configuration, and retrieve incidental spending budgets.
Discard budgets. Only Go's rolling, weekly and monthly meters contribute limits. Their
percentages are bounded by the source to 0 through 100 and reset values are milliseconds.
Missing Go allowance, signed-out state and malformed quota fields remain distinct.
Client-controlled configured endpoints may be contacted before a response is rejected.
No network-destination enforcement is claimed for a trusted client's own behavior.
