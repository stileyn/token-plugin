# Local CLI account limits

Account limits are off until you explicitly connect and enable a selected native client
in Settings. Supported protocols are Codex 0.179.0 and OpenCode 2.6.5. Qualification uses
isolated synthetic subprocesses. Live accounts, desktop interaction and physical
accessibility have not been qualified.

Choose the client, read its disclosure, select a local native executable and choose
Connect & enable. Select the native client executable itself. Scripts, non-native or
unsigned images, altered code and set-ID files are rejected before launch. The app checks signature integrity, all architectures and
the selected arm64 code identity without online revocation checks. This does not prove
the publisher or notarization. Normal OS launch policy applies. A changed executable
requires a new selection.

One direct connection per client can be active in an app session. Codex and Go may coexist.
Settings identifies the bound workspace with a masked hint. Replacement requires explicit
confirmation of the current connection and completes only after verification. Cancellation
or failed setup preserves a still-valid previous connection and other clients. Disable and
Disconnect invalidate pending results. Connections, executable selections and their consent
are not restored after quitting. No account IDs, readings or CLI consent are saved in defaults.

Codex uses a bounded app-server session. It initializes experimental response fields,
acknowledges initialization, reads account identity with `refreshToken=false`, requests
`account/rateLimits/read` with `excludeResetCreditDetails=true`, then rechecks identity.
No thread, model, login, reset, credit or account-report operation is requested.
The separate account-report choice is stored per verified connection in Settings but
starts no report request or adapter in this build.
The same ChatGPT user and workspace must surround the quota response. Its account proof
must match and contain the typed permission that this client validates against both.
Missing or changed proof withdraws old values and requires reconnection. Malformed counters
after valid proof follow the ordinary invalid-response and stale-data path.

Keyed Codex model allowances take precedence over the legacy summary. Legacy fallback
preserves logical bucket identity and remains partial. An empty keyed map cannot erase
pending windows. Human labels use reported durations, and reset values use Unix seconds.
A percentage or account-wide permission does not establish a per-window provider block.

OpenCode uses fixed `api get` requests for service information, its active OpenCode
integration, usage limits, integration again and service information again. It requires the
same supported managed-service version and nonzero process ID, active stored OAuth
connection, directory and observed workspace. The neutral app-owned directory is reused
through the session. No service is replaced or stopped by Agent Usage.

This binds a client connection lifetime, not a verified member identity or an Orca
association. In-place credential replacement and switch-back cannot be detected from
these snapshots. Reconnect after such changes. Go contributes only rolling, weekly and
monthly meters with explicit limited flags, percentages from 0 through 100 and millisecond
reset values. No Go allowance, signed-out identity and an unsupported client or service
remain distinct. Spending budgets do not contribute values.

A selected client may start or reuse its service, refresh authentication or provider
configuration, and contact client-controlled configured endpoints before a response is
rejected. OpenCode may also retrieve budgets and record the temporary location in its own
project metadata. Agent Usage discards budgets and does not edit client databases or
settings to clean that metadata. No network-destination enforcement is claimed for a
trusted client's behavior. No credentials or client binary are bundled.

Native pipe reads drain stdout and stderr together under one elapsed deadline and a shared
output budget. RPC frames are bounded. Cancellation and timeout stop only the owned child,
with bounded caller cleanup and eventual reaping. Other services and subprocess groups
are never signalled. The authoritative bounds are in
[QuotaProcessPolicy](../AgentUsage/QuotaProcessPolicy.swift) and
[QuotaRefreshPolicy](../AgentUsage/QuotaRefreshPolicy.swift). Raw output and client errors
are not logged. Rotation, navigation and disclosure do not start checks.

The contracts follow the versioned [Codex account protocol](https://github.com/openai/codex/blob/rust-v0.179.0/codex-rs/app-server-protocol/src/protocol/v2/account.rs),
[Codex handler](https://github.com/openai/codex/blob/rust-v0.179.0/codex-rs/app-server/src/request_processors/account_processor.rs)
and [OpenCode limits API](https://github.com/anomalyco/opencode/blob/v2.6.5/packages/core/src/usage-limits.ts).
Before claiming live support, separately verify signed-client selection, service startup,
authorized identity and workspace changes, all reported windows, cancellation, reconnection
and keyboard accessibility. Use the client's own usage view when automatic limits are unavailable.
