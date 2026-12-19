# Agent Usage

Agent Usage is a native macOS menu bar utility in development for Apple silicon
and macOS 14 or later. It keeps activity recorded on this Mac separate from
optional account reports and subscription limits.

Select a local OpenCode SQLite database, Codex home or Kimi Code home in Settings
to use the offline history dashboard. Each source is independently opt-in.
The robot opens Today, 7 days, 30 days and All time, with provider and model
details in This Mac. Refresh rereads the enabled sources.
The selection is restored on launch; it can be replaced, disabled or removed.
No source is discovered or read before selection.

Ordinary Debug and Release builds show setup or unavailable states until a
source is enabled. Account reports, subscription limits and the remaining client readers
are not connected. No credentials or model requests are needed. Synthetic data
is limited to tests and an explicit Debug preview. No downloadable release is
available.

See [local setup and accounting](docs/local-history.md) and the
[development guide](docs/development.md) for the pinned toolchain, background
checks and the separately authorized Interactive workflow.
