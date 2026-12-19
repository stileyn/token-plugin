# Agent Usage

Agent Usage is a native macOS menu bar utility in development for Apple silicon
and macOS 14 or later. It keeps activity recorded on this Mac separate from
optional account reports and subscription limits.

The current Debug build is a synthetic preview. The robot opens an overview of
sample subscription limits and four local usage periods. Each period opens
usage statistics with This Mac and All devices views inside the same panel.
Settings are read-only.

The preview is not connected to local-history readers or provider services.
A read-only OpenCode reader is tested separately with synthetic fixtures.
The preview does not read client credentials or real usage data. Release builds
show unavailable data instead of synthetic activity. No downloadable release is
available.

See the [development guide](docs/development.md) for the pinned toolchain,
background checks and the separate Interactive test workflow.
