# Agent Usage

Agent Usage is a native macOS menu bar utility in development for Apple silicon
and macOS 14 or later. It keeps activity recorded on this Mac separate from
optional account reports and subscription limits.

Select a local OpenCode SQLite database, Codex home or Kimi Code home in Settings
to use the offline history dashboard. Add several stores per client, each independently opt-in.
The robot opens Today, 7 days, 30 days and All time, with provider and model
details in This Mac. Refresh rereads the enabled sources.
Selections are restored on launch; each store can be disabled or removed.
Find local sources checks metadata only; history is read after an explicit Add.

Ordinary Debug and Release builds show setup or unavailable states until a
source is enabled. Account reports remain unconnected. Optional Codex 0.179.0 and
OpenCode 2.6.5 account limits require explicit selection and consent in Settings.
These direct client connections last only for the app session and are qualified with
synthetic subprocesses. See [CLI limits and access boundaries](docs/cli-limits.md).
No model requests are needed. Synthetic data
is limited to tests and an explicit Debug preview. No downloadable release is
available.

See [local setup and accounting](docs/local-history.md) and the
[development guide](docs/development.md) for the pinned toolchain, background
checks and the separately authorized Interactive workflow.
