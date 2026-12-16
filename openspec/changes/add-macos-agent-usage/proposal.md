# Proposal

## Why

The Omarchy Agents panel answers two questions in one click. How close am I to each subscription limit, and which models consumed tokens on this computer? On macOS those answers are scattered across clients, session files and account dashboards.

## What Changes

- Build **Agent Usage** (working name), a native macOS menu bar utility. Clicking the same smiling robot as in Omarchy opens a panel with daily sessions, provider plans, usage meters, reset countdowns and local history.
- Rotate a single line under Agents through seven-day and daily tokens, the leading model, the busiest weekday, today's human prompts and today's sessions. Use local history and skip unavailable figures.
- Make the entire Today, 7 days, 30 days and All time controls clickable. Show each period's model breakdown, request counts and tokens in place. Use only history saved on this Mac. Label account-wide limits separately, even when the same subscription is used on other devices.
- Prioritize Codex, OpenCode Go, Kimi Code and **Command Code through OpenCode**. Support Claude Code and Z.ai GLM Coding Plan as well. Track the client and the provider independently so a routed request contributes once.
- Include local Orca terminal and Chat UI sessions recorded by those clients. Detect separate local agent stores and recognize shared data and copied history.
- Enable online meters individually. Reuse compatible quota readers, prioritizing the existing Kimi and Command Code integrations. Keep local history usable offline and explain missing or stale data. Give a direct way to check a provider manually when live access is unavailable.
- Start with a personally built Apple silicon app. Document a separate signed, notarized release path for sharing later.

Out of scope are cross-device sync, remote PC access, standalone Command Code CLI import, terminal launchers, prompt or account editing, daily cost estimates and automatic updates.

## Capabilities

### New Capabilities

- `menu-bar-dashboard` presents usage, limits and settings through an accessible Mac interface.
- `local-usage` accounts for recorded model responses on this Mac across clients, dates, archives and branches.
- `subscription-limits` displays independent, opt-in account quota sources and their freshness.
- `macos-distribution` defines a local install, safe replacement and prerequisites for distributing a release.

### Modified Capabilities

None. This is a new project.

## Impact

A new macOS target will read selected local session stores, maintain a disposable usage cache and optionally use provider clients or services. No backend, Omarchy installation or shared account database is required. This proposal changes no client settings and ships no application.

See the [Homebrew comparison](design.md#1-reuse-compatible-readers), [data sources](design.md#3-read-local-history) and [build and delivery plan](design.md#5-build-and-deliver-a-mac-app). The [tasks](tasks.md) track implementation and verification.
